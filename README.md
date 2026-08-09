# teddys_trainers

크로스핏 박스(센터) 회원용 Flutter 앱. 로그인 → 내 센터 목록 → 수강권 확인 → 수업 예약까지의 흐름을 다룹니다.

이번 범위에서 실제로 동작하는 기능은 **수업 예약**이며, 수강권 구매·굿즈 구매·문의하기는 자리만 잡고 "준비 중"으로 안내합니다.

## 지금 바로 실행하기

Firebase 프로젝트가 아직 없어도 전체 흐름이 동작합니다. 기본 백엔드가 인메모리 구현이라 더미 센터 2개가 미리 들어 있습니다.

```bash
flutter pub get
flutter run
```

로그인 화면에서 **Google로 시작하기**를 누르면 로컬 데모 계정으로 진입합니다. (인메모리 백엔드에서는 실제 OAuth를 타지 않습니다.)

> 인메모리 백엔드는 프로세스가 살아 있는 동안만 상태를 유지합니다. 앱을 재시작하면 초기화됩니다.

## 개발 명령

```bash
flutter analyze                        # 정적 분석
flutter test                           # 전체 테스트
flutter test test/domain/session_generator_test.dart          # 단일 파일
flutter test --plain-name "정원이 차면 더 이상 예약되지 않는다"     # 단일 테스트
dart format .
```

## 구조

```
lib/
├── app/          라우팅(go_router), 테마, MaterialApp
├── core/         Firebase/Fake 전환(di), 에러, KST 시간 유틸, 공용 UI, FCM
├── data/         인메모리 백엔드, Firestore 매퍼
└── features/     auth · gym · membership · home · reservation
                  각 feature는 domain / data / presentation 3레이어
```

의존 방향은 `presentation → domain ← data`입니다. `domain`은 Flutter도 Firebase도 import하지 않으므로 순수 Dart로 테스트됩니다.

### 백엔드 전환

`lib/core/di/repository_providers.dart` 한 곳에서 Fake/Firebase를 고릅니다. 그 위 레이어는 도메인 인터페이스에만 의존하므로 전환이 리팩터링이 아니라 플래그 하나입니다.

```bash
flutter run                                  # 인메모리 (기본값)
flutter run --dart-define=USE_FIREBASE=true  # Firestore
```

인메모리 백엔드는 데모용이 아니라 Firestore 구현과 **동일한 `ReservationRules`**를 호출합니다. 예약 테스트가 이걸 직접 검증하는 이유입니다.

### 예약 정합성

정원(기본 25명) 초과와 횟수권 차감은 동시성에 직접 노출되는 지점이라 **트랜잭션이 필수**입니다.

- `WriteBatch`는 원자적이지만 조건 검사를 못 해 정원 상한을 강제할 수 없습니다.
- `FieldValue.increment(1)`은 상한이 없어 24/25에서 5명이 동시에 누르면 29가 됩니다.

그래서 `FirestoreReservationRepository`는 `runTransaction` 안에서 세션 카운터 문서를 읽고 **읽은 값 + 1**을 명시적으로 씁니다. `FieldValue.increment`로 바꾸면 그 필드가 충돌 감지에서 빠져 정원 검사가 무력화되므로 절대 바꾸지 마세요.

문서 ID는 모두 결정적입니다.

| 컬렉션 | 문서 ID | 효과 |
|---|---|---|
| `users/{uid}/memberships` | `{gymId}` | 같은 센터 중복 등록 불가 |
| `gyms/{gymId}/sessions` | `{yyyyMMdd}_{classTimeId}` | 트랜잭션 안에서 쿼리 없이 정원 잠금 |
| `reservations` | `{uid}_{gymId}_{yyyyMMdd}_{classTimeId}` | 중복 예약 차단, 재시도 멱등 |

취소 시 횟수 복구 여부는 현재 수강권 종류가 아니라 **예약 문서에 스냅샷된 `countConsumed`**로 판단합니다. 그래야 예약과 취소 사이에 수강권을 바꿔도 쓰지 않은 횟수가 복구되지 않습니다.

### 수업 시간 커스터마이즈

`ClassTime.id`는 `'0600'` 같은 시각 문자열이고 **리스트 인덱스가 아닙니다**. 세션·예약 ID가 여기서 파생되므로, 센터가 시간표를 바꿔도 과거 예약의 정체성이 깨지면 안 됩니다.

- 시간을 바꿀 때는 **새 id를 추가**하고, 기존 슬롯은 `weekdays: []`로 비활성화하세요.
- 슬롯별 `capacity`는 센터 기본 정원(`defaultCapacity`)보다 우선합니다.

더미 데이터의 두 센터는 일부러 다르게 잡혀 있어, "센터별 커스텀"이 실제로 동작하는지 눈으로 확인할 수 있습니다.

| 센터 | 시간표 | 정원 |
|---|---|---|
| 크로스핏 강남 박스 | 기본 8슬롯 (06/10/11/17/18/19/20/21) | 25 |
| 크로스핏 성수 박스 | 07(평일만)/09/18/20(월수금) | 15, 20시 슬롯만 8 |

### 시간대

한국은 서머타임이 없어 `core/time/kst.dart`가 고정 +9 오프셋으로 처리하고 `timezone` 패키지를 쓰지 않습니다. Firestore에는 항상 UTC로 저장하고 표시할 때만 KST로 변환합니다. `dateKey`(yyyyMMdd)는 항상 KST 기준입니다.

## 말로 예약하기

예약 화면의 **말로 예약** 버튼은 "다음 주 월수금 저녁 7시" 같은 문장을 슬롯 후보로 바꿔 확인 화면에 올립니다. 예약 자체는 기존 경로 그대로 `ReservationRules` → 트랜잭션을 탑니다. **모델은 제안만 하고 판정에는 관여하지 않습니다.**

```
문장 → BookingParser → buildAiBookingPlan → 확인 화면 → reserve() → 결과
                        (순수 함수, 미리보기)            (기존 트랜잭션)
```

파서는 리포지토리와 같은 방식으로 갈립니다.

| 모드 | 구현 |
|---|---|
| 기본(인메모리) | `StubBookingParser` — 기기 안에서 도는 작은 한국어 파서. Firebase도 과금도 없이 흐름 전체가 돌고, 위젯 테스트도 이걸로 돕니다 |
| `USE_FIREBASE=true` | `FunctionsBookingParser` — `parseBooking` Callable Function 호출 |

미리보기가 보여주는 잔여 좌석은 **참고값**입니다. 스트림에서 읽은 값이라 트랜잭션이 도는 시점엔 이미 낡았을 수 있고, 최종 판정은 언제나 `ReservationRules`가 합니다.

### 남용을 막는 다섯 겹

Callable 엔드포인트는 로그인만 하면 누구나 부를 수 있습니다. 가입은 30초면 되므로 **인증은 방어가 아닙니다.** 무료 LLM 프록시로 쓰이지 않도록 이렇게 막습니다.

1. **출력에 자유 텍스트가 없습니다.** 응답은 슬롯 목록 + `ok`/`no_match`/`ambiguous`/`out_of_scope` 4지선다뿐이고, 안내 문구는 앱이 렌더링합니다. 모델이 산문을 꺼낼 통로가 구조적으로 없습니다.
2. **해당 센터 수강권 보유자만** 호출할 수 있습니다. 가입만 한 계정은 `permission-denied`.
3. **1인 1일 20회 쿼터.** `users/{uid}/aiUsage/{yyyyMMdd}`에 트랜잭션으로 기록하고, 모델 호출 **전에** 차감합니다 — 그래야 실패를 무한 재시도로 쓸 수 없습니다.
4. **입력 200자 / 출력 600토큰 상한.** 1회 최대 비용이 산술적으로 고정됩니다.
5. 모델이 없는 시간을 지어내면 **서버가 시간표와 대조해 걸러냅니다.**

App Check(`enforceAppCheck`)는 `functions/src/index.ts`에 주석으로 준비돼 있습니다. Play Console / App Store Connect 등록이 끝나면 켜세요.

### 배포

Blaze(종량제) 요금제와 [Anthropic API 키](https://console.anthropic.com)가 필요합니다.

```bash
cd functions && npm install
firebase functions:secrets:set ANTHROPIC_API_KEY
firebase deploy --only functions
```

모델은 `claude-opus-5`, effort는 `low`입니다. 시간표는 센터마다 고정이라 시스템 프롬프트에 프롬프트 캐싱을 걸어뒀고, 같은 센터의 두 번째 요청부터 입력 비용이 크게 떨어집니다.

## Firebase 연결하기

프로젝트 **`teddys-trainers`**가 연결되어 있습니다. 현재 등록된 플랫폼은 **Android뿐**이고, Firestore는 `asia-northeast3`, 로그인은 Google만 켜져 있습니다.

> **클론한 뒤 처음 빌드한다면 4~5번을 직접 돌려야 합니다.** `google-services.json`과 `lib/firebase_options.dart`는 저장소 공개를 전제로 `.gitignore`에 넣어두었습니다. 없으면 Gradle이 google-services 플러그인 단계에서 실패합니다.

1. ✅ [Firebase 콘솔](https://console.firebase.google.com)에서 프로젝트 생성
2. ✅ **Firestore Database 만들기** → 프로덕션 모드 → 위치 **`asia-northeast3`(서울)**
   ※ 리전은 이후 변경 불가
3. ✅ **Authentication → Sign-in method**에서 **Google** 사용 설정
   (Apple은 유료 Apple Developer Program이 필요해 보류 — 심사 제출 전에는 필수)
4. CLI 준비
   ```bash
   npm install -g firebase-tools
   firebase login
   dart pub global activate flutterfire_cli
   ```
5. ✅ 프로젝트 루트에서
   ```bash
   flutterfire configure --project=teddys-trainers --platforms=android
   ```
   iOS를 추가할 때 `--platforms=android,ios`로 다시 돌리면 됩니다.
6. ✅ **Android SHA 등록 (Google 로그인 필수)**
   ```bash
   cd android && ./gradlew signingReport
   ```
   `~/.android/debug.keystore`가 없으면 `Error: Missing keystore`만 나오므로 먼저 만드세요.
   ```bash
   keytool -genkeypair -v -keystore ~/.android/debug.keystore \
     -storepass android -keypass android -alias androiddebugkey \
     -keyalg RSA -keysize 2048 -validity 10000 \
     -dname "CN=Android Debug,O=Android,C=US"
   ```
   등록과 재발급은 콘솔 없이 CLI로 됩니다.
   ```bash
   firebase apps:android:sha:create <appId> <SHA-1>
   firebase apps:sdkconfig android <appId> --out android/app/google-services.json
   ```
   재발급을 빠뜨리면 `google-services.json`에 `oauth_client`가 비어 `ApiException: 10`으로 실패합니다.
7. **iOS**: Xcode에서 `Push Notifications`, `Background Modes → Remote notifications`, `Sign in with Apple` capability를 추가하고, `Info.plist`의 `CFBundleURLTypes`에 `GoogleService-Info.plist`의 `REVERSED_CLIENT_ID`를 넣으세요. 이 세 capability는 **유료 Apple Developer Program**이 있어야 붙습니다.

   **CocoaPods와 Podfile은 쓰지 않습니다.** Flutter 3.44는 iOS 플러그인을 Swift Package Manager로 가져오므로 `ios/Podfile`이 생성되지 않습니다. 대신 `IPHONEOS_DEPLOYMENT_TARGET`이 **15.0 이상**이어야 합니다 — `firebase_core`가 iOS 15를 요구해서 13.0이면 빌드가 깨집니다.
8. **APNs 키**: Apple Developer에서 `.p8` 키를 만들어 Firebase 클라우드 메시징에 업로드
9. ✅ 보안 규칙 배포
   ```bash
   firebase deploy --only firestore:rules
   ```
   인덱스는 필요 없습니다 — 예약 조회 쿼리가 모두 등호 필터라 단일 필드 인덱스로 처리됩니다.
10. ✅ 더미 센터 2개를 `gyms` 컬렉션에 입력
    규칙이 `gyms` 쓰기를 전면 금지하므로 앱으로는 넣을 수 없습니다. 콘솔에서 손으로 넣거나,
    서비스 계정 키로 `tool/seed_gyms.mjs`를 돌리세요. 값은 `InMemoryBackend.seedGyms()`와 같습니다.
    ```bash
    npm install firebase-admin
    node tool/seed_gyms.mjs ~/Downloads/<프로젝트>-firebase-adminsdk-*.json
    ```
    서비스 계정 키는 **진짜 비밀키**입니다. 콘솔 → 프로젝트 설정 → 서비스 계정에서 발급하고,
    저장소에 넣지 마세요(`.gitignore`에 패턴을 걸어뒀습니다).

## 주의: 프로젝트 위치

이 프로젝트는 `~/develop/` 아래에 있어야 합니다. `~/Documents`·`~/Desktop`·`~/Downloads`·iCloud Drive는 macOS TCC 보호 대상이라, Gradle처럼 프로세스를 깊게 스폰하는 빌드 도구가 `Operation not permitted`로 실패할 수 있습니다. (실제로 `~/Documents`에서 이 문제를 겪고 옮겼습니다.)

## 남은 작업

- **`parseBooking` 배포** — 앱 쪽은 완성돼 있고 인메모리 파서로 동작합니다. 실제 모델을 붙이려면 Blaze 업그레이드 + API 키 등록 + `firebase deploy --only functions`가 남았습니다.
- **카카오 로그인** — Firebase Auth에 Kakao 제공자가 없어 Cloud Functions의 Custom Token 발급이 선행되어야 합니다. 현재는 버튼만 노출하고 "지원되지 않습니다"로 안내하며, 착수 시 `AuthRepository.signInWithKakao()` 한 곳만 채우면 됩니다.
- **FCM 발송 서버** — 앱은 토큰 등록과 수신(포그라운드/백그라운드)만 구현되어 있습니다. 수업 시작 전에 실제로 알림을 보내려면 예약을 훑어 발송하는 Cloud Function이 필요합니다. FCM에는 클라이언트 예약 발송 기능이 없습니다.
- **정원·차감의 서버 강제** — `firestore.rules`의 주석 참고. 규칙만으로는 완전히 막을 수 없어, 최종적으로는 `reserve`/`cancel`을 Callable Function으로 옮기고 클라이언트의 `memberships`·`sessions` 쓰기를 금지해야 합니다.
- **회원 탈퇴** — 소셜 로그인이 있는 앱은 App Store 심사 규정(5.1.1(v))상 앱 내 계정 삭제가 필수입니다. 없으면 리젝됩니다.
- **Android 실기기 빌드 검증** — `flutter build apk`를 아직 완주하지 못했습니다. AGP 9.0.1 + Kotlin 2.3.20 조합에서 Firebase 플러그인 빌드가 깨지면 `android/settings.gradle.kts`의 AGP를 8.7~8.9로 낮추는 것이 가장 빠른 우회입니다.
