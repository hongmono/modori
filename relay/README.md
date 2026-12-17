# 폰 알림 릴레이

허브가 새 소식이 있을 때 폰을 깨우도록 돕는 작은 서버입니다. Cloudflare Workers 무료 요금제에서 돕니다. 무료 한도를 다 쓴 날에는 같은 주소로 예비 서버가 대신 답하게 할 수 있습니다.

폰을 깨우려면 앱을 만든 사람의 Firebase 키가 필요합니다. 이 키를 모든 허브에 나눠 줄 수 없어서 릴레이만 키를 갖습니다. 릴레이는 "깨어나세요"라는 정해진 신호만 보냅니다. 내용은 폰이 자기 허브에서 직접 가져옵니다.

```
폰   ── 푸시 토큰 ──▶ 릴레이 ── 핸들 ──▶ 폰 ── 핸들 ──▶ 허브      (등록, 가끔)
허브 ── 핸들 ──▶ 릴레이 ── 정해진 신호 ──▶ Google ──▶ 폰          (새 소식마다)
폰   ◀───────────── 내용, Tailscale 안에서 ─────────────▶ 허브
```

릴레이가 없어도 앱과 허브는 정상 동작합니다. 앱을 열어 둔 동안에만 새 소식을 받습니다. 허브는 읽음 신호를 1분에 한 번, 위젯 신호를 30분에 한 번까지 묶어 보냅니다.

## 규약

모든 요청은 `POST`이고 본문은 값 하나뿐인 글자열입니다. JSON도, 다른 칸도, 주소 뒤의 `?`도 받지 않습니다.

| 주소 | 보내는 쪽 | 본문 | 성공 |
|---|---|---|---|
| `/v1/register/android` | 앱 | 푸시 토큰 | `201`, 본문은 핸들 |
| `/v1/wake/message` | 허브 | 핸들 | `204` |
| `/v1/wake/reads` | 허브 | 핸들 | `204` |
| `/v1/wake/widgets` | 허브 | 핸들 | `204` |
| `/v1/revoke` | 앱 또는 허브 | 핸들 | `204` |

`message`는 새 메시지, `reads`는 다른 기기에서 읽음, `widgets`는 홈 화면 위젯 변경입니다. `message`만 높은 우선순위로 보냅니다. Google에 보내는 내용은 [코드 속 상수](src/fcm.ts)라서 허브가 바꿀 수 없습니다.

| 응답 | 뜻 | 할 일 |
|---|---|---|
| `400` | 이 릴레이가 만든 핸들이 아니거나 다른 것이 섞임 | 핸들을 버리고 앱이 다시 등록 |
| `410` | 폐기했거나 오래됐거나 앱이 지워진 폰 | 핸들을 버리고 앱이 다시 등록 |
| `429` | 오늘 횟수를 다 씀. 등록은 너무 잦음 | `Retry-After` 뒤에 다시 |
| `503`, 그 밖의 응답 | Google이나 릴레이의 일시 문제 | 핸들은 그대로 두고 1분 뒤 한 번만 다시 |

- **핸들:** 푸시 토큰을 릴레이만 열 수 있게 암호화한 값입니다(AES-256-GCM). 한 글자라도 바뀌거나 붙으면 열리지 않습니다. 270일 뒤 만료됩니다.
- **토큰 갱신:** 새 토큰으로 다시 등록해 새 핸들을 허브에 줍니다. 앱은 30일마다 한 번 다시 등록합니다.
- **폐기:** 그 폰의 핸들을 모두 끊습니다. 다시 등록하면 새 핸들이 동작합니다.
- **하루 횟수:** 폰마다 새 메시지 500번, 조용한 신호(`reads`와 `widgets` 합계) 200번입니다. 여러 번 등록해도 늘지 않습니다. 한국 시각 오전 9시(UTC 0시)에 다시 셉니다.
- **등록 남용:** 한 네트워크에서 1분에 10번쯤까지 받습니다. 등록만으로는 아무것도 저장하지 않아서 가짜 등록이 쌓이지 않습니다.
- **잘못된 토큰:** Google이 그 토큰이 끝났다고 답하면 `410`으로 알립니다. 릴레이 설정이 잘못된 경우는 `503`이라서 멀쩡한 핸들을 지우지 않습니다.

iOS는 아직 없습니다. 핸들 안에 플랫폼 칸이 있어서 나중에 `/v1/register/ios`를 더할 수 있습니다.

## 무엇이 지나가고 무엇을 저장하나

개인정보 안내에 옮겨 적을 사실입니다.

**릴레이가 절대 받지 않는 것:** 메시지 내용, 제목, 보낸 사람, 대화 이름, 파일, 허브 주소, 계정.

**지나가는 것**

- 앱이 등록할 때: 폰의 푸시 토큰(Google이 앱 설치마다 주는 번호)과 폰의 IP 주소. IP는 1분 횟수를 세는 데만 쓰고 릴레이가 저장하지 않습니다. 예비 서버는 그 횟수를 1분쯤 메모리에만 둡니다.
- 허브가 깨울 때: 핸들, 신호 종류 세 가지 중 하나, 보낸 시각, 허브의 IP 주소. 릴레이 코드는 이때 IP를 읽지 않습니다.
- 릴레이가 Google에 보내는 것: 푸시 토큰과 신호 종류.

**저장하는 것** (Cloudflare 서버, 폰마다 한 줄. 예비 서버가 있으면 그 서버가 답한 만큼 같은 항목)

| 항목 | 기간 |
|---|---|
| 폰을 가리키는 뒤섞은 번호. 토큰으로 되돌릴 수 없음 | 아래 항목이 있는 동안 |
| 오늘 날짜와 오늘 깨운 횟수 두 개 | 그날이 끝나면 삭제 |
| 폐기한 경우에만, 폐기한 날짜와 순번. 예비 서버에도 둠 | 271일 뒤 삭제 |
| 예비 서버가 폐기를 받은 경우에만, 그 핸들 | Cloudflare에 전할 때까지. 보통 그날 UTC 0시 직후 |

- Cloudflare는 이 저장소를 지난 30일 안의 시점으로 되돌리는 기능을 제공합니다. 지운 값도 그동안은 복구될 수 있습니다.
- 요청 기록(로그)은 꺼 두었습니다. 실패하면 `send 500`처럼 단계와 번호만 출력하고 저장하지 않습니다.
- 운영자는 암호를 푸는 열쇠를 갖고 있어서 핸들이 손에 들어오면 토큰을 볼 수 있습니다. 토큰으로 메시지를 읽을 수는 없습니다.

**다른 회사가 처리하는 것**

- Cloudflare(미국): 모든 요청의 IP 주소와 시각을 처리합니다. 처리 장소는 전 세계일 수 있습니다.
- Google(미국): 앱의 설치 번호를 보관하고, 삭제를 요청하면 [180일 안에](https://firebase.google.com/support/privacy) 지웁니다.

## 비용

2026-12-16에 공식 문서로 확인했습니다. **Workers 무료(Free) 요금제인 계정에 올려야 합니다.** 무료 요금제는 한도를 넘으면 요금이 나오지 않고 멈춥니다. 유료(Paid) 요금제인 계정은 월 5달러부터이고 넘은 만큼 요금이 나옵니다.

| 항목 | 무료 한도 | 넘으면 |
|---|---|---|
| [Workers 요청](https://developers.cloudflare.com/workers/platform/limits/#daily-requests) | 하루 100,000번, 계정 전체 합계 | 예비 서버가 있으면 UTC 0시까지 예비 서버가 답함. 없으면 오류 1027을 돌려주고 멈춤 |
| [Workers CPU](https://developers.cloudflare.com/workers/platform/limits/#cpu-time) | 요청마다 10ms | 계속 넘으면 그 요청만 오류 1102 |
| [Durable Objects 요청](https://developers.cloudflare.com/durable-objects/platform/pricing/) | 하루 100,000번 | 예비 서버가 있으면 Worker가 넘김. 없으면 오류가 나고 UTC 0시까지 멈춤 |
| Durable Objects 쓰기 | 하루 100,000줄 | 같음 |
| Durable Objects 저장 | 5GB | 쓰기가 실패함 |
| [FCM 보내기](https://firebase.google.com/pricing) | 무료. [1분에 600,000개](https://firebase.google.com/docs/cloud-messaging/throttling-and-quotas) | 429를 받고 다음 분에 풀림 |

깨우기 한 번은 Workers 요청 1번, Durable Objects 요청 1번, 쓰기 1줄을 씁니다. 폰마다 하루에 한 번 정리하는 몫이 조금 더 듭니다. 폰 한 대가 하루 50번 깨어난다면 **약 1,800대**까지라고 계산했습니다. 실제로 재 본 값은 아닙니다.

알아 둘 점

- 누군가 요청을 하루 100,000번 쏟아부으면 예비 서버가 없는 릴레이는 그날 모두의 알림이 멈춥니다. 요금은 나오지 않고, 앱을 열면 새 소식은 그대로 보입니다. 코드로는 막을 수 없습니다. 거절한 요청도 횟수에 들어가기 때문입니다.
- 자기 도메인을 연결하면 무료 [요청 제한 규칙 1개](https://developers.cloudflare.com/waf/rate-limiting-rules/#availability)(IP마다 10초 단위)를 앞에 둘 수 있습니다. 막힌 요청이 Workers 횟수에서 빠지는지는 문서에서 확인하지 못했습니다.
- 등록 제한에 쓰는 [Rate Limiting](https://developers.cloudflare.com/workers/runtime-apis/bindings/rate-limit/)은 지역마다 대략 셉니다. 문서에 요금제 조건이 없어 무료로 보았고, 처음 배포할 때 확인해야 합니다.
- Cloudflare는 `workers.dev` 주소를 [취미용으로 권합니다](https://developers.cloudflare.com/workers/configuration/routing/workers-dev/). 널리 배포하려면 자기 도메인이 낫습니다. 앱에 넣은 주소는 나중에 바꾸기 어렵습니다.
- FCM은 푸시 토큰을 Firebase 설치 ID로 [바꾸는 중](https://firebase.google.com/docs/reference/fcm/rest/v1/projects.messages)입니다. 지금 쓰는 `token` 칸은 전환 기간 동안 둘 다 받습니다. 끝나는 날짜는 문서에 없습니다.

## 시험

```sh
cd relay
npm ci
npm test
```

Node 24 이상이 필요합니다(26에서 확인). Cloudflare의 로컬 실행기로 실제 배포 파일을 돌리고 Google은 가짜로 바꿉니다. 계정이나 키가 필요 없고 밖으로 푸시를 보내지 않습니다.

허브까지 이어서 시험하려면 저장소 루트에서 허브를 먼저 빌드합니다.

```sh
cargo build --locked -p modori-hub --features test-serve
cd relay && npm run test:hub
```

## 하루 한도 지켜보기

`node usage.ts`가 오늘(UTC) 계정 전체의 Workers와 Durable Objects 요청 수를 한 줄로 보여 줍니다. 70%(또는 `node usage.ts 50000`처럼 적은 횟수)를 넘으면 끝 코드가 `1`, 확인에 실패하면 `2`입니다. `CLOUDFLARE_ACCOUNT_ID`와, Account Analytics 읽기 권한만 있는 `CLOUDFLARE_API_TOKEN`이 필요합니다. 한 시간마다 실행하도록 예약해 두세요.

## 내 릴레이 올리기

1. Firebase 프로젝트를 만들고 앱 ID로 Android 앱을 등록합니다. Spark(무료) 요금제면 충분합니다.
2. 메시지 보내기 권한(`cloudmessaging.messages.create`)만 있는 서비스 계정을 만들고 JSON 키를 받습니다.
3. Cloudflare 무료 계정에 로그인합니다. `npx wrangler login`
4. 비밀 값을 넣습니다. 값은 Cloudflare에만 남습니다.

   ```sh
   openssl rand -base64 32 | npx wrangler secret put SEAL_KEY
   npx wrangler secret put FCM_SERVICE_ACCOUNT < 서비스-계정.json
   ```

5. 예비 서버가 없으면 `wrangler.jsonc`의 `BACKUP`을 `"off"`로 둡니다. 같은 주소 뒤에 `src/server.ts`(`npm run serve`)를 예비 서버로 돌릴 때만 `"on"`입니다. `"on"`인데 예비 서버가 없으면 예비 서버가 확인할 때까지 폐기가 `503`으로 끝나지 않습니다.
6. `npx wrangler deploy`로 올립니다. 이 Cloudflare 계정에 있는 자기 도메인을 쓰려면 `--domain push.example.org`를 붙입니다. `workers.dev` 주소에는 Cloudflare 계정 이름이 들어가서 꺼 두었습니다. 도메인이 없으면 `wrangler.jsonc`의 `workers_dev`를 `true`로 바꿉니다. 주소를 저장소 루트 `branding.json`의 `pushRelay`에 적습니다. 비워 두면 폰 알림 없이 빌드됩니다.

`SEAL_KEY`를 바꾸면 모든 핸들이 끊기고 폰마다 앱을 한 번 열어야 다시 이어집니다. 키가 새어 나갔을 때만 바꾸세요. 서비스 계정 키는 언제든 새로 발급해 4번을 다시 하면 됩니다. 문제가 있으면 `npx wrangler tail`로 실패 단계와 번호를 볼 수 있습니다. 이 명령을 켠 동안에는 접속 IP가 화면에 보일 수 있습니다.
