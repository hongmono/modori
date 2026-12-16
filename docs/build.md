# 빌드 안내

모든 명령은 따로 적지 않으면 저장소 루트에서 실행합니다.

## 준비

- Rust stable과 C 빌드 도구
- Python 3
- 앱을 빌드하려면 Flutter 3.47.7
- Android: JDK 17, Android SDK, NDK 28.2.13676358, `cargo install cargo-ndk --version 4.1.2 --locked`, `rustup target add aarch64-linux-android x86_64-linux-android`
- macOS: Xcode Command Line Tools
- Linux: Ubuntu 24.04(glibc 2.38) 이상, `clang cmake ninja-build pkg-config libgtk-3-dev`
- Windows: Visual Studio 2022의 C++ 데스크톱 개발 도구

## 이름과 그림 바꾸기

`branding.json`을 고친 뒤 실행합니다. 플랫폼별 이름, 앱 ID, 아이콘 파일이 만들어집니다. 만들어진 파일은 직접 고치지 않습니다.

```sh
python3 scripts/branding.py
```

아이콘을 다시 만들 때는 ImageMagick의 `magick`이 필요합니다.

| 항목 | 뜻 |
|---|---|
| `name`, `nameEn` | 한국어와 영어 제품 이름 |
| `slug` | 허브 명령의 이름, 데이터 폴더, 배포 파일 이름에 쓰는 영문 소문자 |
| `androidApplicationId`, `bundleId` | 앱 ID. **처음 배포하기 전에 본인 것으로 바꾸고 그 뒤에는 바꾸지 않습니다.** 바꾸면 다른 앱이 됩니다 |
| `appleTeamId` | macOS 앱 업데이트를 검사할 Apple 개발자 팀 ID |
| `icon`, `notificationIcon` | 앱 아이콘과 알림 아이콘 그림 |
| `color`, `notificationColor` | 대표 색 |
| `defaultHubUrl` | 앱에 미리 넣을 허브 주소. 비우면 첫 화면에서 물어봅니다 |
| `appReleases`, `hubReleases`, `hubUpdateKey` | [업데이트 주소](#업데이트-주소) |

대화 화면의 캐릭터는 `app/assets/character/`, 비서의 얼굴 그림은 `app/assets/images/`, 비서의 첫 이름과 호칭은 `app/assets/installation.json`에 있습니다. 배포할 때 바꿔야 하는 그림은 [NOTICE](../NOTICE.md)에 적었습니다.

## 앱 빌드

```sh
cd app
flutter pub get --enforce-lockfile
flutter build apk --release --target-platform android-arm64
flutter build linux --release
flutter build windows --release
```

macOS는 루트에서 `python3 scripts/build-macos.py`를 실행합니다. 결과는 `app/build/mac-out/`에 있고, 빌드한 맥에서만 바로 열 수 있습니다. 남에게 주려면 Developer ID 서명과 공증이 필요합니다.

iOS는 Xcode와 Apple 개발자 계정이 필요합니다. `app/ios/Runner.xcworkspace`에서 본인 팀을 고르고 빌드합니다.

### Android 서명

`keytool`로 본인 열쇠를 만들고 저장소 밖에 보관합니다. 열쇠를 잃으면 설치된 앱을 업데이트할 수 없습니다. `~/.config/modori-app/key.properties`에 경로와 암호를 적습니다.

```properties
storeFile=/절대/경로/release.jks
storePassword=...
keyAlias=...
keyPassword=...
```

파일 대신 `MODORI_KEYSTORE`, `MODORI_KEYSTORE_PASSWORD`, `MODORI_KEY_ALIAS`, `MODORI_KEY_PASSWORD` 환경 변수도 됩니다. 열쇠가 없으면 서명하지 않은 APK가 나오며 기기에 설치되지 않습니다. 시험할 때는 `flutter run`을 씁니다.

## 업데이트 주소

세 값은 처음에 비어 있습니다. **비어 있으면 앱과 허브가 인터넷에서 업데이트를 찾지 않습니다.**

### 앱

`appReleases`에 `계정/저장소`를 넣고 다시 빌드합니다. Android와 macOS 앱이 그 저장소의 최신 GitHub 릴리스에서 다음 파일을 찾습니다.

| 기기 | 파일 |
|---|---|
| Android | `release.json`, `modori.apk` |
| macOS | `release-macos.json`, `modori-macos.zip` |

```json
{"versionCode": 12, "versionName": "1.2.0", "sha256": "설치 파일의 SHA-256", "notes": "바뀐 점"}
```

`versionCode`는 `app/pubspec.yaml`의 `version`에서 `+` 뒤 숫자입니다. Android는 같은 열쇠로 서명해야 하고, macOS는 `appleTeamId` 팀의 Developer ID 서명과 공증이 필요합니다.

### 허브

허브는 서명한 배포 파일만 설치합니다. 본인 열쇠를 만들고 공개키를 `hubUpdateKey`에, 배포 저장소를 `hubReleases`에 넣습니다. 비밀 열쇠는 저장소에 넣지 마세요. OpenSSL 3이 필요합니다.

```sh
openssl genpkey -algorithm ED25519 -out ~/hub-signing.pem
openssl pkey -in ~/hub-signing.pem -pubout -outform DER | tail -c 32 | base64
```

배포할 때는 다섯 플랫폼의 허브를 `MODORI_RELEASE_VERSION=1.2.0`으로 빌드합니다. 실행 파일의 이름을 `<slug>-macos-arm64`, `<slug>-macos-x64`, `<slug>-linux-arm64`, `<slug>-linux-x64`, `<slug>-windows-x64.exe`로 바꿔 `dist/<slug>/`에 두고 실행합니다.

```sh
sh scripts/package-kit.sh https://github.com/계정/저장소/releases/latest/download
MODORI_HUB_SIGNING_KEY=~/hub-signing.pem python3 scripts/sign-hub-update.py hub-v1.2.0 dist/<slug>
```

폴더의 파일을 모두 `hub-v1.2.0` 릴리스에 올립니다. 앱 릴리스와 허브 릴리스는 서로 다른 저장소에 두세요. 둘 다 최신 릴리스를 읽습니다.

## 테스트

```sh
cargo test --locked --workspace
python3 scripts/test-branding.py
cargo build --locked --release -p modori-hub && python3 scripts/test-kit.py   # macOS, Linux
python3 scripts/test-hub-update.py                                            # OpenSSL 3 필요
cd app && flutter analyze && flutter test
cd android && ./gradlew :app:testDebugUnitTest                                # Java 21 필요. APK를 한 번 빌드한 뒤 실행
```

`flutter test`는 macOS에서 만든 화면 그림과 비교합니다. 다른 운영체제에서는 글자 모양이 달라 그림 비교만 실패할 수 있습니다. 이름이나 그림을 바꾼 뒤에는 달라진 화면을 확인하고 `flutter test --update-goldens`로 갱신합니다. 앱 테스트의 예시 자료는 모두 지어낸 것입니다.
