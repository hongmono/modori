# 빌드 안내

모든 명령은 따로 적지 않으면 저장소 루트에서 실행합니다.

## 준비

- Rust stable과 C 빌드 도구
- Python 3
- 앱을 빌드하려면 Flutter 3.50.1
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
| `androidApplicationId`, `bundleId` | 앱 ID. **처음 배포하기 전에 본인 것으로 바꾸고 그 뒤에는 바꾸지 않습니다.** 바꾸면 다른 앱이 되고 저장한 자료도 이어지지 않습니다. Android ID에는 하이픈을, `bundleId`에는 밑줄을 쓸 수 없습니다 |
| `androidNamespace` | Android 코드의 패키지 이름. 앱 ID와 달라도 됩니다. 홈 화면에 놓은 위젯이 이 이름을 기억하므로 배포한 뒤에는 바꾸지 않습니다. 밑줄과 대문자는 쓸 수 없습니다 |
| `appleTeamId` | macOS 앱 업데이트를 검사할 Apple 개발자 팀 ID |
| `macUpdateBundle` | macOS 업데이트 압축 파일 안의 앱 이름. 비우면 `<nameEn>.app`입니다. 배포한 뒤 `nameEn`을 바꿀 때만 옛 이름을 적습니다 |
| `copyright` | macOS와 Windows 파일 정보에 적을 저작권자 |
| `icon`, `notificationIcon` | 앱 아이콘과 알림 아이콘 그림 |
| `color`, `notificationColor` | 대표 색 |
| `defaultHubUrl` | 앱에 미리 넣을 허브 주소. 비우면 첫 화면에서 물어봅니다 |
| `appReleases`, `hubReleases`, `hubUpdateKey` | [업데이트 주소](#업데이트-주소) |
| `pushRelay` | 앱이 꺼진 폰을 깨울 [내 릴레이](../relay/README.md#내-릴레이-올리기)의 `https` 주소. 앱과 허브를 같은 값으로 빌드합니다. Android 앱에는 그 릴레이와 같은 Firebase 프로젝트의 `app/android/app/google-services.json`도 필요합니다. iOS 앱은 그 릴레이의 APNs 키와 같은 팀으로 서명합니다. 비우면 앱을 열어 둔 동안에만 새 소식을 받고, iOS에서는 알림 설정이 나오지 않습니다 |
| `privacyUrl` | 설정의 "개인정보 안내"가 브라우저로 여는 `https` 주소. 내 릴레이를 운영한다면 본인의 안내를 적습니다. 비우면 줄이 나오지 않습니다 |
| `sponsorUrl` | 설정의 "개발자 후원하기"가 브라우저로 여는 `https` 주소. 비우면 줄이 나오지 않습니다. iOS에서는 값이 있어도 나오지 않습니다 |

대화 화면의 캐릭터는 `app/assets/character/`, 비서의 얼굴 그림은 `app/assets/images/`, 비서의 첫 이름과 호칭은 `app/assets/installation.json`에 있습니다. 배포할 때 바꿔야 하는 그림은 [NOTICE](../NOTICE.md)에 적었습니다.

## 앱 빌드

```sh
cd app
flutter pub get --enforce-lockfile
flutter build apk --release --split-debug-info=build/symbols --target-platform android-arm64
flutter build linux --release --split-debug-info=build/symbols
flutter build windows --release --split-debug-info=build/symbols
```

`--split-debug-info`는 앱에서 함수 이름표를 떼어 메모리를 줄입니다. 오류 기록을 읽을 때 `flutter symbolize`가 쓰므로 `build/symbols`(macOS는 `app/build/mac-symbols`)를 배포한 앱과 함께 보관하세요.

macOS는 루트에서 `python3 scripts/build-macos.py`를 실행합니다. 결과는 `app/build/mac-out/`에 있고, 빌드한 맥에서만 바로 열 수 있습니다. 처음에는 통화에 쓰는 WebRTC를 내려받습니다(`flutter_webrtc`가 적어 둔 주소와 SHA-256). `app/build/webrtc/`에 두고 다시 씁니다. 남에게 주려면 Developer ID 서명과 공증이 필요합니다.

iOS는 Xcode와 Apple 개발자 계정이 필요합니다. 처음에는 `PLATFORM_NAME=iphoneos sh scripts/build-ios-core.sh`로 코어를 먼저 빌드합니다(시뮬레이터는 `iphonesimulator`). 위젯 그림 라이브러리는 Xcode가 `scripts/build-ios-art.sh`로 빌드합니다. `app/ios/Runner.xcworkspace`에서 본인 팀을 고르고 빌드합니다.

iOS 앱에는 알림 서비스 확장(`<bundleId>.NotificationService`)이 들어 있습니다. 릴레이가 깨우면 이 확장이 Tailscale 안에서 허브에 새 메시지를 물어 알림 글을 채우고, 닿지 않으면 "새 소식이 있어요"를 그대로 보여 줍니다. 앱과 확장은 Keychain 그룹 `<팀 ID>.<bundleId>.shared`로 허브 주소와 설정을 나눕니다. 앱 ID에는 Push Notifications와 App Group `group.<bundleId>`를 켭니다. 그룹은 앱과 홈 화면 위젯 확장(`<bundleId>.HomeWidgets`)이 허브 주소를 나누는 데 씁니다. Debug 빌드는 APNs 개발 환경, Release 빌드는 운영 환경을 씁니다. 명령줄 Release 빌드는 앱과 확장의 프로필 이름을 `MODORI_IOS_PROFILE`, `MODORI_IOS_EXTENSION_PROFILE`, `MODORI_IOS_WIDGETS_PROFILE`로 넘깁니다(`app/ios/Flutter/Release.xcconfig`, `app/ios/NotificationService/Release.xcconfig`, `app/ios/HomeWidgets/Release.xcconfig`). 같은 이름의 명령줄 `PROVISIONING_PROFILE_SPECIFIER`는 Swift 패키지가 거부하므로 쓰지 않습니다.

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
| macOS | `release-macos.json`, `modori-macos.zip` (사람이 받는 파일은 `modori-macos.dmg`) |

```json
{"versionCode": 12, "versionName": "1.2.0", "sha256": "설치 파일의 SHA-256", "notes": "바뀐 점"}
```

`versionCode`는 `app/pubspec.yaml`의 `version`에서 `+` 뒤 숫자입니다. Android는 같은 열쇠로 서명해야 하고, macOS는 `appleTeamId` 팀의 Developer ID 서명과 공증이 필요합니다.

`prepare` 명령([아래](#한-릴리스로-공개))이 만들어 줍니다.

### 허브

허브는 서명한 배포 파일만 설치합니다. 본인 열쇠를 만들고 공개키를 `hubUpdateKey`에, 배포 저장소를 `hubReleases`에 넣습니다. 비밀 열쇠는 저장소에 넣지 마세요. OpenSSL 3이 필요합니다.

```sh
openssl genpkey -algorithm ED25519 -out ~/hub-signing.pem
openssl pkey -in ~/hub-signing.pem -pubout -outform DER | tail -c 32 | base64
```

배포할 때는 다섯 플랫폼의 허브를 `MODORI_RELEASE_VERSION=1.2.0`으로 빌드합니다. 버전은 `app/pubspec.yaml`의 `+` 앞부분과 같게 합니다. 실행 파일의 이름을 `<slug>-macos-arm64`, `<slug>-macos-x64`, `<slug>-linux-arm64`, `<slug>-linux-x64`, `<slug>-windows-x64.exe`로 바꿔 `dist/<slug>/`에 두고 실행합니다.

```sh
sh scripts/package-kit.sh https://github.com/계정/저장소/releases/download/v1.2.0
MODORI_HUB_SIGNING_KEY=~/hub-signing.pem python3 scripts/sign-hub-update.py v1.2.0 dist/<slug>
```

### 한 릴리스로 공개

앱과 허브를 같은 저장소의 같은 릴리스에 올립니다. `appReleases`와 `hubReleases`에 같은 저장소를 넣습니다. 모두 최신 릴리스를 읽으므로 **빠진 파일이 있는 릴리스를 최신으로 공개하면 업데이트가 끊깁니다.** 아래 명령은 파일이 모두 있을 때만 공개합니다.

서명한 `modori.apk`, 공증한 `modori-macos.zip`과 `modori-macos.dmg`, `modori-linux-x64.tar.gz`, `modori-windows-x64.zip`을 허브 파일과 같은 폴더에 둡니다. 저장소에는 `v1.2.0` 태그를 먼저 올립니다. [GitHub CLI](https://cli.github.com) 로그인, Android SDK, Mac이 필요합니다.

```sh
python3 scripts/public-release.py prepare v1.2.0 dist/<slug>
python3 scripts/public-release.py check v1.2.0 dist/<slug>
python3 scripts/public-release.py publish v1.2.0 dist/<slug>
```

Linux나 Windows 앱을 내지 않으려면 `--without linux`처럼 적습니다.

### 공식 릴리스

공식 앱과 허브는 이 저장소의 [`release.yml`](../.github/workflows/release.yml)이 만듭니다. `v1.2.0` 태그를 올리면 시작합니다.

1. 허브 다섯 개와 Android, macOS, Linux, Windows 앱을 빌드합니다. 허브는 빌드한 컴퓨터에서 설치, 사용, 제거까지 해 봅니다. 같은 때 **iphone** 작업이 iPhone 앱을 빌드해 서명합니다.
2. 하나라도 실패하면 여기서 멈춥니다. 허브가 모두 성공하면 **sign hubs** 작업이 Mac 허브를 서명하고 공증하고, 허브 업데이트에 서명합니다. 앱도 모두 성공하면 **sign** 작업이 Mac 앱을 서명하고 공증하고, APK를 서명한 뒤 모든 파일을 확인해 비공개 초안에 올립니다.
3. 허브 서명이 끝나면 바로, 이미 공개된 허브가 초안에 들어갈 새 허브로 바뀌는지 Linux, Windows, macOS에서 봅니다.
4. iPhone 앱까지 모두 성공하면 **approve** 작업이 environment `publish`의 승인을 기다립니다. 승인은 이 한 번뿐입니다. 승인하면 **publish** 작업이 iPhone 앱을 Apple의 API로 TestFlight에 올리고 Apple의 확인이 끝날 때까지 기다린 뒤, 초안을 최신 릴리스로 공개합니다. 이 작업은 Linux에서 돌고, 앞의 Mac 작업이 서명을 확인해 초안에 넣은 파일과 똑같을 때만 공개합니다.

Android 앱의 Rust 코어는 앱을 빌드하는 동안 다른 컴퓨터 두 대가 ABI마다 하나씩 만들고(**core** 작업), 앱 빌드가 받아 넣습니다. Gradle이 받는 라이브러리는 [`android-cache.yml`](../.github/workflows/android-cache.yml)이 `main`에서 저장해 둔 것을 씁니다. 캐시가 없으면 새로 받을 뿐 결과는 같습니다.

서명 열쇠와 인증서는 environment `release`의 비밀 값에만 있습니다. 이 environment는 `v*` 태그와 `main`에서만 쓸 수 있어 PR과 포크는 읽지 못합니다. 손으로 시작할 때는 `main`에서 태그를 고르고, `publish`를 끄면 초안까지만 갑니다. 릴리스 안내는 `docs/release-notes/v1.2.0.md`가 있으면 그 내용을 씁니다.

| 비밀 값 | 내용 |
|---|---|
| `APPLE_SIGNING_P12`, `APPLE_SIGNING_P12_PASSWORD` | Developer ID Application과 Apple Distribution 인증서(base64) |
| `NOTARY_API_KEY`, `NOTARY_API_KEY_ID`, `NOTARY_API_ISSUER` | 공증에 쓰는 App Store Connect API 키 |
| `ASC_API_KEY`, `ASC_API_KEY_ID`, `ASC_API_ISSUER` | TestFlight 업로드에 쓰는 App Store Connect API 키 |
| `IOS_PROFILE_APP`, `IOS_PROFILE_EXTENSION`, `IOS_PROFILE_WIDGETS` | 앱, 알림 확장, 위젯 확장의 App Store 프로필(base64) |
| `ANDROID_KEYSTORE`, `ANDROID_KEYSTORE_PASSWORD` | Android 서명 키(base64, 별칭 `modori`) |
| `HUB_UPDATE_SIGNING_KEY` | 허브 업데이트 서명 열쇠(PEM). 공개키는 `hubUpdateKey` |

Apple용 빌드, 서명, macOS 업데이트 시험은 GitHub의 Mac 대신 내 Mac에서 할 수 있습니다. 저장소 변수 `MAC_BUILDER`를 `own`으로 두면 이 작업들이 `own-mac-<실행 번호>` 라벨의 [self-hosted runner](https://docs.github.com/actions/hosting-your-own-runners)를 기다립니다. 한 번만 바꾸려면 손으로 시작할 때 `mac`을 고릅니다. 변수가 없으면 GitHub의 Mac을 씁니다.

App Store Connect는 2027년 4월부터 iOS 27 SDK(Xcode 27) 이상으로 빌드한 iPhone 앱만 받습니다. GitHub의 `macos-26` Mac에는 아직 Xcode 26까지만 있어서, `scripts/release/ios-archive.sh`는 iOS SDK가 27보다 낮으면 멈춥니다. 그동안 공식 릴리스는 Xcode 27 이상이 있는 내 Mac(`own`)에서 합니다.

공개 저장소에 runner를 늘 등록해 두면 남의 PR이 그 컴퓨터에서 실행될 수 있습니다. 작업 하나마다 새 가상 Mac을 만들고 그 작업 하나만 받는 runner(just-in-time)를 붙였다가 지우세요. 공식 릴리스는 이렇게 합니다. 가상 Mac에는 GitHub의 Mac처럼 `/Applications/Xcode_<버전>.app`, Rust, `gh`, JDK 17, Android `build-tools`가 있어야 하고, `sudo`가 암호 없이 되어야 합니다. 홈 폴더에 `flutter-<버전>`이 있으면 새로 받지 않고 그것을 씁니다.

저장소 변수 `PUBLIC_GOOGLE_SERVICES_JSON`에는 공개 앱의 `google-services.json`을 둡니다. 앱 안에 그대로 들어가는 값이라 비밀 값이 아닙니다.

## 테스트

```sh
cargo test --locked --workspace
python3 scripts/test-branding.py
cargo build --locked -p modori-hub --features test-serve && python3 scripts/test-kit.py   # macOS, Linux
python3 scripts/app-fixtures.py                                               # 앱 시험 자료가 허브 응답과 같은지
python3 scripts/test-hub-update.py                                            # OpenSSL 3 필요
python3 scripts/test-public-release.py                                        # OpenSSL 3 필요, macOS, Linux
python3 scripts/test-testflight.py                                            # OpenSSL 필요
cd app && flutter analyze && flutter test
cd android && ./gradlew :app:testDebugUnitTest                                # Java 21 필요. APK를 한 번 빌드한 뒤 실행
```

`flutter test`는 macOS에서 만든 화면 그림과 비교합니다. 다른 운영체제에서는 글자 모양이 달라 그림 비교만 실패할 수 있습니다. 이름이나 그림을 바꾼 뒤에는 달라진 화면을 확인하고 `flutter test --update-goldens`로 갱신합니다. 앱 테스트의 예시 자료는 모두 지어낸 것입니다.
