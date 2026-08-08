# 크로스핏 회원 앱 구현 계획

## Context

`teddys_trainers`는 현재 `flutter create` 직후의 빈 스캐폴드입니다 (`lib/main.dart`는 카운터 템플릿, 의존성은 `cupertino_icons`뿐). 여기에 크로스핏 박스(센터) 회원용 앱을 처음부터 구축합니다.

핵심 사용자 흐름: **로그인 → 홈(내 박스 목록) → 센터 상세(수강권 잔여 확인) → 수업 예약(날짜·시간 선택, 정원/횟수 차감)**. 이번 범위에서 실제로 구현하는 기능은 **수업 예약 하나**이며, 수강권 구매·굿즈 구매·문의하기는 자리만 잡고 "준비중" 처리합니다.

확정된 기술 결정 (사용자 선택):
| 항목 | 선택 |
|---|---|
| 백엔드 | Firebase (Auth + Firestore) |
| 상태관리 | Riverpod (`flutter_riverpod`) |
| 푸시 | FCM — **앱 측 수신만 구현**, 발송 서버(Cloud Functions)는 추후 |
| 소셜 로그인 | 카카오 + Google + Apple |
| Firebase 프로젝트 | 아직 없음 → 콘솔 설정 절차 안내 포함 |

가장 신경 쓸 지점은 **예약의 정합성**입니다. "정원 25명 초과 금지"와 "횟수권 차감/복구"는 동시성 문제에 직접 노출되므로 Firestore 트랜잭션 설계가 이 계획의 중심입니다.

---

## 1. 레이어 아키텍처

**Feature-first + 3레이어(presentation / domain / data) + 공용 core.** 의존 방향은 `presentation → domain ← data`.

| 레이어 | 책임 | 금지 |
|---|---|---|
| `domain` | 순수 Dart 엔티티, 리포지토리 **인터페이스**, 유스케이스 | Flutter·Firebase import 금지 |
| `data` | DTO/매퍼, 리포지토리 **구현**, 트랜잭션 | UI 참조 금지 |
| `presentation` | 화면, 위젯, Riverpod Notifier | `Timestamp`/`DocumentSnapshot` 직접 참조 금지 |
| `core` | Firebase 인스턴스, 공용 위젯/에러/시간 유틸, FCM | 특정 feature 지식 금지 |

### Riverpod 배선 (4단 파이프라인으로 통일)
```
firebaseFirestoreProvider (core)
  → gymRemoteDataSourceProvider (data)
    → gymRepositoryProvider (data, 반환 타입은 domain 인터페이스)
      → myGymsStreamProvider (presentation, StreamProvider.family.autoDispose)  ← 읽기
      → reservationControllerProvider (presentation, AsyncNotifier)             ← 쓰기
```
- **읽기**는 `StreamProvider.family.autoDispose` — Firestore 실시간 반영을 그대로 쓰고 수동 refresh를 없앰. `autoDispose`로 날짜 전환 시 리스너 누적 방지.
- **쓰기**는 `AsyncNotifier` — 성공 시 토스트, 실패 시 예외→한글 메시지 매핑.
- 테스트는 `ProviderScope(overrides: [...repositoryProvider.overrideWithValue(Fake...)])`.
- **codegen(freezed/riverpod_generator) 미도입.** Dart 3 `sealed class` + 패턴 매칭으로 union이 해결되고 매퍼는 수기로 충분. 이 규모에서 build_runner는 순손실.

### 디렉터리 구조
```
lib/
├── main.dart                          # ProviderScope + Firebase.initializeApp
├── app/{app.dart, router.dart, routes.dart, theme.dart}
├── core/
│   ├── firebase/{firebase_options.dart, firebase_providers.dart}
│   ├── error/{app_exception.dart, error_message.dart}
│   ├── time/{kst.dart, date_format.dart}
│   ├── ui/{app_snack_bar.dart, async_value_view.dart, empty_view.dart, coming_soon.dart}
│   └── notifications/{fcm_service.dart, local_notification_service.dart, notification_providers.dart}
├── features/
│   ├── auth/
│   │   ├── domain/{app_user.dart, auth_repository.dart}
│   │   ├── data/{app_user_dto.dart, google_sign_in_service.dart, apple_sign_in_service.dart,
│   │   │         kakao_sign_in_service.dart, auth_repository_impl.dart}
│   │   └── presentation/{auth_providers.dart, splash_screen.dart, login_screen.dart,
│   │                     widgets/social_login_button.dart}
│   ├── gym/
│   │   ├── domain/{gym.dart, class_time.dart, gym_repository.dart}
│   │   ├── data/{gym_dto.dart, class_time_dto.dart, gym_repository_impl.dart}
│   │   └── presentation/{gym_providers.dart, gym_picker_screen.dart, gym_detail_screen.dart,
│   │                     widgets/{gym_tile,membership_summary_card,action_grid}.dart}
│   ├── membership/
│   │   ├── domain/{membership.dart, membership_repository.dart}
│   │   ├── data/{membership_dto.dart, membership_repository_impl.dart}
│   │   └── presentation/membership_providers.dart
│   ├── home/presentation/{home_screen.dart, widgets/my_gym_card.dart}
│   └── reservation/
│       ├── domain/{class_session.dart, reservation.dart, session_generator.dart,
│       │           reservation_repository.dart,
│       │           usecases/{create_reservation.dart, cancel_reservation.dart}}
│       ├── data/{reservation_dto.dart, reservation_repository_impl.dart}   # runTransaction
│       └── presentation/{reservation_providers.dart, reservation_screen.dart,
│                         widgets/{date_strip.dart, session_card.dart}}
└── dev/seed_dummy_gyms.dart           # --dart-define=SEED=true 일 때만
test/
├── widget_test.dart                   # ★ 스톡 파일 재작성 필수
├── helpers/{pump_app.dart, fakes.dart}
├── domain/{session_generator_test.dart, membership_test.dart}
└── usecases/{create_reservation_test.dart, cancel_reservation_test.dart}
firestore.rules
```

---

## 2. 도메인 모델

**Gym** — `id, name, address, description, imageUrl, timeZone('Asia/Seoul'), defaultCapacity(25), classTimes: List<ClassTime>`

**ClassTime** (센터별 커스텀 수업시간) — `id, hour, minute, durationMinutes, capacity(nullable→gym기본값), weekdays: List<int>, label`
- `id`는 `'0600'`처럼 **시각 문자열 (리스트 index 절대 금지)**. sessionId가 여기서 파생되므로 센터가 시간을 바꿔도 과거 예약 id가 깨지면 안 됨.
- 기본값 상수 `kDefaultClassTimes`: `0600, 1000, 1100, 1700, 1800, 1900, 2000, 2100` (8개).
- 운영 규칙: 시간 변경 시 **새 id를 추가**하고 기존 것은 `weekdays: []`로 비활성화.

**Membership** — Dart 3 `sealed class`로 기간권/횟수권 union:
```dart
sealed class Membership {
  final String id;    // == gymId
  final String userId, gymId;
  final DateTime startAt;
  final bool active;
  bool get isUsable;
  String get summaryLabel;   // "23일 남음" / "7회 남음"
}
final class PeriodMembership extends Membership {  // 기간권
  final DateTime endAt;
  int get remainingDays;     // KST 기준, endAt 당일 포함
}
final class CountMembership extends Membership {   // 횟수권
  final int totalCount, usedCount;
  final DateTime? expiresAt;
  int get remainingCount => totalCount - usedCount;
}
```
UI는 `switch (membership) { PeriodMembership m => ..., CountMembership m => ... }` — 타입 추가 시 컴파일 에러로 누락 감지.
**`usedCount`를 저장하고 `remaining`을 계산**하는 방향이 중요 (감사·복구에 유리하고 보안 규칙에서 delta ±1 제한이 쉬움).

**ClassSession** — **저장하지 않고 파생**. Firestore에는 카운터 문서만 존재(예약 발생 시 지연 생성).
```dart
class ClassSession {
  final String id;         // '{yyyyMMdd}_{classTimeId}'  ← 결정적
  final String gymId, dateKey, classTimeId;
  final DateTime startAt;  // UTC 절대시각
  final int capacity;      // 생성 시점 스냅샷
  final int reservedCount; // 카운터 문서에서 병합, 없으면 0
  bool get isFull => reservedCount >= capacity;
  bool get isPast;
}
```
`session_generator.dart`(순수 함수, 단위 테스트 최우선):
`generateSessions({Gym gym, DateTime dateKst})` → ① `weekdays` 필터 ② `startAt = KST(y,m,d,h,min).toUtc()` ③ `capacity = classTime.capacity ?? gym.defaultCapacity` ④ 시간 오름차순.
화면에서 이 결과에 해당 날짜 카운터 스트림을 좌측 조인해 `reservedCount`를 채움.

**Reservation** — `id('{uid}_{gymId}_{yyyyMMdd}_{classTimeId}'), userId, gymId, sessionId, dateKey, classTimeId, startAt, status(reserved|cancelled), membershipType, countConsumed, createdAt, cancelledAt`

---

## 3. Firestore 데이터 모델 & 트랜잭션 ★핵심

```
gyms/{gymId}                                  # 더미 2개, 클라이언트 read-only
    name, address, description, imageUrl, timeZone, defaultCapacity: 25,
    classTimes: [{id, hour, minute, durationMinutes, capacity, weekdays, label}, ...]
gyms/{gymId}/sessions/{yyyyMMdd_classTimeId}  # 정원 카운터 (지연 생성)
    gymId, dateKey, classTimeId, startAt, capacity, reservedCount
users/{uid}
    displayName, email, photoUrl, provider, createdAt, fcmTokens: []
users/{uid}/memberships/{gymId}               # docId = gymId
    type:'period'|'count', startAt, active, endAt | totalCount, usedCount, expiresAt
reservations/{uid_gymId_yyyyMMdd_classTimeId} # 최상위
    userId, gymId, sessionId, dateKey, classTimeId, startAt,
    status, membershipType, countConsumed, createdAt, cancelledAt
```

### ID 설계 근거
- `memberships` docId = **gymId** → "센터 등록"과 "수강권 보유"가 동일 레코드가 되어 **중복 등록이 구조적으로 불가능**.
- `sessions` docId = **`{dateKey}_{classTimeId}`** → **필수**. Firestore 트랜잭션 안에서는 쿼리 실행이 불가하고 문서 `get`만 가능하므로, 정원 카운트를 위한 이 비정규화 카운터가 없으면 트랜잭션으로 정원을 잠글 수 없음.
- `reservations` docId 결정적 → 중복 예약 원천 차단 + 재시도에 멱등.

### 인덱스
`reservations`: `userId ASC, startAt ASC` / `userId ASC, status ASC, startAt ASC` 복합 인덱스.

### 트랜잭션 필요성 — **필수. 배치 쓰기로는 불가.**
`WriteBatch`는 원자적이지만 조건 검사가 없고, `FieldValue.increment(1)`은 **상한(25)을 강제할 수 없음**. 배치/increment만 쓰면 24/25에서 5명 동시 요청 시 29가 되고(오버부킹), 잔여 1회로 두 슬롯 동시 예약이 모두 성공(double-spend). `runTransaction`의 낙관적 동시성 제어로 세션 카운터 문서 1개가 직렬화 지점이 됨.

**예약 생성:**
```
runTransaction((tx) async {
  // read를 모두 write보다 먼저 (Firestore 제약)
  sessionSnap = tx.get(gyms/{gymId}/sessions/{sessionId})
  memberSnap  = tx.get(users/{uid}/memberships/{gymId})
  resSnap     = tx.get(reservations/{reservationId})

  !memberSnap.exists || !active         → MembershipNotFound
  resSnap.exists && status=='reserved'  → AlreadyReserved (멱등)
  startAt < now                         → SessionClosed
  period && endAt < 오늘KST              → MembershipExpired
  count  && total-used <= 0             → NoRemainingCount
  reserved = sessionSnap.exists ? reservedCount : 0
  reserved >= capacity                  → SessionFull   ★정원 강제

  tx.set(sessionRef, {..., reservedCount: reserved + 1}, merge:true)
  tx.set(reservationRef, {..., status:'reserved', countConsumed: isCount})
  if (isCount) tx.update(membershipRef, {'usedCount': usedCount + 1})
});
```
> **`reservedCount`는 반드시 "읽은 값 + 1" 명시값으로 쓸 것.** `FieldValue.increment(1)`을 쓰면 그 필드가 충돌 감지 대상에서 사실상 빠져 정원 검사가 무의미해짐.

**예약 취소:**
```
runTransaction((tx) async {
  resSnap, sessionSnap, memberSnap 순서로 get
  !resSnap.exists              → ReservationNotFound
  status == 'cancelled'        → return (★멱등, 중복 복구 방지)

  tx.update(resRef,     {status:'cancelled', cancelledAt: now})
  tx.update(sessionRef, {'reservedCount': max(0, reserved - 1)})
  if (resSnap.countConsumed) tx.update(membershipRef, {'usedCount': max(0, usedCount - 1)})
});
```
복구 판단을 현재 `membershipType`이 아니라 **예약 문서에 스냅샷된 `countConsumed`**로 하는 것이 double-refund 방지의 핵심.

---

## 4. 인증 플로우

```
main() → Firebase.initializeApp → runApp
authStateProvider = StreamProvider<AppUser?>  (authStateChanges + users/{uid} 병합)
GoRouter.redirect:  loading→'/splash' | null→'/login' | 로그인됨 & '/login','/splash'→'/'
```
`refreshListenable`에 `authStateChanges`를 브리지한 `ValueNotifier`를 연결. 스플래시는 `AsyncLoading` 동안만 노출(별도 타이머 없음). 로그인 성공 후 `users/{uid}` upsert(`merge:true`, 최초 `createdAt: serverTimestamp`) → FCM 토큰 등록.

**Google** — `google_sign_in`으로 `idToken` → `GoogleAuthProvider.credential` → `signInWithCredential`.
- ⚠️ **google_sign_in 7.x에서 API가 크게 변경**됨 (`signIn()` → `initialize()` + `authenticate()`). 구버전 예제 붙여넣기 금지, 설치된 버전의 example 확인 필수.
- Android는 **SHA-1/SHA-256 등록 + google-services.json 재다운로드** 없으면 `ApiException: 10`.

**Apple** — `sign_in_with_apple` + nonce(SHA-256, `crypto`) → `OAuthProvider('apple.com').credential(idToken:, rawNonce:)`.
- 1차는 **iOS에서만 버튼 노출**(`Platform.isIOS`). Android/Web은 Service ID + 웹 리다이렉트가 추가로 필요.
- 최초 1회만 이름/이메일을 주므로 그때 `users/{uid}`에 저장.

**Kakao** — ⚠️ **Firebase Auth에 Kakao 제공자가 없습니다.**
정석은 `kakao_flutter_sdk_user` 로그인 → 액세스 토큰을 Cloud Functions로 전달 → 서버가 카카오 `/v2/user/me`로 검증 후 `createCustomToken` → 앱이 `signInWithCustomToken`. **서버 검증이 신뢰의 전부이며 클라이언트로 옮길 방법은 없습니다.**

서버 작업을 미뤘으므로 **중간안: 익명 계정 브리지** — Kakao 로그인 성공 → `signInAnonymously()` → `users/{uid}`에 `provider:'kakao'`, `kakaoId`, `nickname` 저장. `AuthRepository.signInWithKakao()` 시그니처는 그대로 두고 `kakao_sign_in_service.dart` 내부만 나중에 교체(교체 지점 1개 파일).

**보안 트레이드오프 (반드시 인지):**
- 서버가 이 uid의 카카오 신원을 **검증할 수 없음** — 두 신원이 암호학적으로 연결되지 않음.
- **앱 재설치/기기 변경 시 새 익명 uid가 발급되어 기존 예약·수강권 접근 불가.** 회피 불가한 실사용 결함.
- → 실사용자를 받을 계획이면 **1차 릴리스에서 카카오는 '준비중'으로 두고 Google/Apple만 오픈**하는 편이 정직함. 데모/내부 검증이면 익명 브리지로 진행.
- **절대 금지:** "카카오 이메일 + 앱에 하드코딩된 규칙으로 파생한 비밀번호"로 Firebase 계정 생성 — 디컴파일하면 누구나 타인 계정에 로그인 가능.

---

## 5. 라우팅 & 뒤로가기 (요구사항 8)

**go_router 채택.** auth redirect를 선언적으로 한 곳에서 처리하고, FCM 알림 탭 → 딥링크가 URL 하나로 끝남.
```dart
'/splash', '/login',
'/' (home) ├─ 'gyms/select'  → GymPickerScreen
           └─ 'gyms/:gymId'  → GymDetailScreen
                └─ 'reserve' → ReservationScreen
```
**중첩(sub-route) 구조가 뒤로가기 요구사항의 핵심입니다.** 이렇게 두면 딥링크로 직접 진입해도 go_router가 부모 스택(Home → Detail → Reserve)을 자동 구성하고, `AppBar`의 `automaticallyImplyLeading`(기본 true)이 pop 가능을 감지해 **← 아이콘을 자동으로 그립니다. 별도 코드 불필요.**
- 화면 내 이동은 `context.pushNamed(...)`.
- **Home만 예외**: `AppBar(automaticallyImplyLeading: false)`. 로그인 성공 후에는 `context.go('/')`(push 아님)로 스택을 갈아치워 로그인 화면으로 되돌아가지 못하게 함.
- Android 하드웨어 백 / iOS 스와이프 백은 이 구조에서 자동 동작.

---

## 6. 패키지

**버전을 손으로 적지 말 것.** pub 해결기가 고르게 하고 `pubspec.lock`을 커밋. Firebase 패키지는 **한 명령에 함께 추가**해야 호환 조합으로 잠깁니다.
```bash
flutter pub add firebase_core firebase_auth cloud_firestore firebase_messaging
flutter pub add flutter_riverpod go_router
flutter pub add google_sign_in sign_in_with_apple crypto kakao_flutter_sdk_user
flutter pub add intl flutter_local_notifications
flutter pub add flutter_localizations --sdk=flutter
flutter pub add --dev mocktail fake_cloud_firestore firebase_auth_mocks
```
- `flutter_local_notifications` — **Android는 포그라운드에서 알림이 자동 표시되지 않음.** 배너 직접 표시 + 알림 채널 생성에 필수.
- `crypto` — Apple nonce SHA-256용.
- `intl` + `flutter_localizations` — 한국어 날짜 포맷, `showDatePicker` 한글화 (`locale: Locale('ko','KR')` + `GlobalMaterialLocalizations.delegates`).

**의도적으로 넣지 않는 것:** `fluttertoast`(→ `ScaffoldMessenger.showSnackBar(behavior: floating)`로 충분), `freezed`/`json_serializable`/`riverpod_generator`(sealed class + 수기 매퍼), `timezone`(한국은 DST 없어 고정 +9로 정확).

---

## 7. 네이티브 설정

### 7-A. Firebase 콘솔 (사용자가 직접 수행)
> **순서 엄수: 앱 ID를 먼저 바꾸고 → 그 다음 `flutterfire configure`.** 반대로 하면 `com.example.*`로 굳어 재작업.

1. 패키지명 확정(예: `kr.teddystrainers.app`) — 7-B, 7-C 먼저 수행
2. Firebase 콘솔 → 프로젝트 추가 `teddys-trainers`
3. **Firestore Database 만들기** → 프로덕션 모드 → 위치 **`asia-northeast3`(서울)** ※ 나중에 변경 불가
4. **Authentication → Sign-in method**: **Google**, **Apple**, **익명**(카카오 브리지용) 사용 설정
5. `npm i -g firebase-tools && firebase login && dart pub global activate flutterfire_cli`
6. `flutterfire configure --project=<ID> --platforms=android,ios`
7. **SHA 등록(Android 필수)**: `cd android && ./gradlew signingReport` → SHA-1/SHA-256을 콘솔에 추가 → **google-services.json 재다운로드**
8. **APNs 키**: Apple Developer → Keys → .p8 생성 → Firebase 클라우드 메시징에 업로드(Key ID, Team ID 포함)
9. **Kakao**: developers.kakao.com → 네이티브 앱 키 복사, Android 패키지명+키해시 / iOS 번들ID 등록, 카카오 로그인 ON, 동의항목 설정
10. 더미 박스 2개 입력 (콘솔 또는 Phase 2 시드 코드 1회 실행)

### 7-B. Android (`android/app/build.gradle.kts`, `AndroidManifest.xml`)
- `namespace` / `applicationId` → `kr.teddystrainers.app` (TODO 주석 제거)
- **`minSdk = 23` 명시** ← firebase_auth 요구 (현재는 `flutter.minSdkVersion` 상속)
- **`isCoreLibraryDesugaringEnabled = true`** + `coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")` ← **flutter_local_notifications 필수. 빠지면 빌드 실패**
- Manifest (현재 권한 0개): `INTERNET`, `POST_NOTIFICATIONS`(Android 13+) 추가, `android:label` → `"테디스 트레이너스"`
- 카카오 리다이렉트 액티비티 `com.kakao.sdk.flutter.AuthCodeCustomTabsActivity` + `scheme="kakao{NATIVE_APP_KEY}" host="oauth"`
- FCM 기본 채널 meta-data: `com.google.firebase.messaging.default_notification_channel_id` = `class_reminder`
- 기존 `<queries>`에 `<package android:name="com.kakao.talk"/>` 추가 (Android 11+ 가시성)
- MainActivity intent-filter에 `FLUTTER_NOTIFICATION_CLICK` 추가

### 7-C. iOS
- **Bundle ID 변경**: Xcode에서 Runner + RunnerTests의 `PRODUCT_BUNDLE_IDENTIFIER`
- **Podfile 생성**: 현재 없음 → `flutter run` 1회 실행 시 자동 생성 → `platform :ios, '15.0'` 주석 해제 + Xcode Deployment Target 15.0 → `cd ios && pod install`
- `GoogleService-Info.plist`가 **Xcode Runner 타겟에 실제 add** 되었는지 확인 (폴더에만 있으면 런타임 크래시)
- Info.plist: `CFBundleDisplayName` → `테디스 트레이너스`, `CFBundleURLTypes`에 ①`REVERSED_CLIENT_ID` ②`kakao{NATIVE_APP_KEY}`, `LSApplicationQueriesSchemes`에 `kakaokompassauth`/`kakaolink`/`kakaoplus`, `UIBackgroundModes`에 `remote-notification`
- Xcode Capabilities: **Push Notifications**, **Background Modes → Remote notifications**, **Sign in with Apple**
- Apple Developer 포털의 App ID에도 동일 capability 체크

### 7-D. 나머지 플랫폼
`linux/macos/windows/web`은 범위 밖. 폴더는 삭제하지 말 것(추후 web 확장 여지).

---

## 8. 구현 단계

각 Phase 종료 시 `flutter analyze` 무경고 + 앱 실행 유지.

| Phase | 내용 | 검증 |
|---|---|---|
| **0. 골격** | applicationId/bundleId/minSdk/desugaring/label, `flutter pub add` 전체, `main.dart` 전면 교체(ProviderScope + MaterialApp.router + ko 로케일 + 빈 Home), **`test/widget_test.dart` 재작성** | analyze 0 issues, `flutter test` 통과, 양 플랫폼 실행 |
| **1. Firebase 연결** | 콘솔 생성 + `flutterfire configure` + `initializeApp`, 규칙은 임시로 인증사용자 허용 | 부팅 예외 없음, `gyms`에 write/read 성공 |
| **2. 도메인+데이터+시드** | 엔티티(sealed Membership), 리포지토리 인터페이스, DTO/매퍼, `session_generator.dart`, 더미 시드 — **박스 A는 기본 8슬롯, 박스 B는 커스텀(07/09/18/20, 정원 15)** ← "센터별 커스텀"이 실제 동작함을 눈으로 확인 | DTO 라운드트립 테스트, gyms 2건, generator 테스트 |
| **3. 인증** | Google → Apple(iOS) → Kakao(익명 브리지) 순, Splash/Login, redirect, `users/{uid}` upsert | 로그인→홈, 재시작 후 유지, 로그아웃 즉시 복귀 |
| **4. 홈+센터등록** (요구 2,3) | 내 박스 목록 / empty("등록된 크로스핏 박스가 없습니다") / FAB(+) → GymPicker(더미 2개) → 수강권 타입 선택(기간권 30일 / 횟수권 10회) → `memberships/{gymId}` 생성 | empty→등록 즉시 반영, 재등록 시 중복 없음 |
| **5. 센터 상세** (요구 4,5) | sealed 패턴 매칭으로 "23일 남음"/"7회 남음" 카드, 버튼 4개(예약만 활성, 나머지 "준비중" 스낵바), 좌상단 ← | 기간권/횟수권 모두 정확, 만료 문구 |
| **6. 예약 화면(읽기)** (요구 6) | 상단 가로 날짜 스트립(오늘~+13일)+`showDatePicker`, 세션 파생 + 카운터 조인, 카드에 `잔여 N/25`, 마감·지난시간 비활성 | 박스별 슬롯 차이 표시, 날짜 전환 시 갱신, 요일 필터 |
| **7. 예약/취소** (요구 7,9) | 유스케이스 + `runTransaction`, 성공 토스트("예약이 완료되었습니다"), 예외→한글 매핑, 카드에 예약됨/취소 | 10→9 차감, 취소 시 9→10 복구, 중복 차단, capacity 2로 낮춰 마감 확인, **에뮬레이터 2대 동시 예약 시 정원 초과 없음** |
| **8. 보안 규칙** | `firestore.rules` 작성 + 배포 | Rules Playground로 타인 membership 쓰기 거부 / gyms 쓰기 거부 / 본인 예약 생성 허용 |
| **9. FCM 수신** (요구 10) | 권한 요청, 토큰→`fcmTokens` arrayUnion + `onTokenRefresh`, `onMessage`(로컬 배너)/`onBackgroundMessage`(top-level 함수 + `initializeApp` 재호출 필수)/`getInitialMessage` → 딥링크, 채널 `class_reminder` 생성 | 콘솔 테스트 메시지로 **포그라운드/백그라운드/종료** 3상태 수신 및 탭 이동 (iOS 실기기 필수) |
| **10. 마감** | 유스케이스 테스트 세트, 위젯 테스트, 로딩/에러/빈 상태 일관화 | 전체 테스트 통과 |

⛳ FCM **발송** 스케줄러 Function은 범위 밖 — `functions/` 자리만 README에 표기.

---

## 9. 테스트 전략

**1순위 — 순수 도메인 (가장 값싸고 회귀 방지 효과 최대)**
- `session_generator_test.dart`: 기본 8슬롯 시간순, `weekdays` 필터, `capacity` 오버라이드 우선, **KST 06:00 → UTC 전날 21:00** 변환
- `membership_test.dart`: `remainingDays` 당일 만료=1일 남음 / 어제 만료=0, 자정 경계, `remainingCount` 0일 때 `isUsable == false`

**2순위 — 유스케이스 (Fake 리포지토리)**

| 케이스 | 기대 |
|---|---|
| 24/25에서 예약 | 성공 → 25 |
| 25/25에서 예약 | `SessionFullException` |
| 횟수권 잔여 1 → 예약 | 성공, used +1 |
| 횟수권 잔여 0 → 예약 | `NoRemainingCountException`, 세션 카운트 불변 |
| 기간권으로 예약 | 성공, **차감 없음** |
| 만료 기간권 | `MembershipExpiredException` |
| 과거 시각 슬롯 | `SessionClosedException` |
| 동일 슬롯 재예약 | `AlreadyReservedException`, 카운트 1회만 증가 |
| 취소 | 세션 −1, used −1 |
| 취소된 예약 재취소 | **no-op**, used 불변 (double refund 방지) |
| 기간권 예약 취소 | 세션만 −1 |

> ⚠️ **`fake_cloud_firestore`의 `runTransaction`은 충돌/재시도를 재현하지 못합니다.** 진짜 오버부킹 검증은 **Firebase 에뮬레이터에 병렬 30건 write**하는 통합 테스트로 별도 확인. 단위 테스트는 "로직이 옳다"까지만 보장.

**3순위 — 위젯** (`pumpApp` 헬퍼 + fake override)
- Login: 소셜 버튼 3개, 탭 시 repository 호출 `verify`
- Home: 빈 목록 문구 / 2건 카드 / **AppBar에 ← 없음**
- GymDetail: "7회 남음"·"23일 남음", 준비중 버튼 비활성, **AppBar에 ← 있음**
- Reservation: 마감 카드 탭 무반응, 성공 시 SnackBar

**★ 필수:** 현재 `test/widget_test.dart`는 `MyApp`/counter를 참조하므로 **Phase 0에서 `main.dart` 교체 즉시 컴파일 에러로 `flutter test` 전체가 실패**합니다. 같은 커밋에서 재작성할 것.

---

## 10. 리스크 / 주의점

1. **오버부킹 — 완화되나 완전 해결 아님.** 트랜잭션이 클라이언트 간 경합은 막지만, **보안 규칙은 "정원 25"를 신뢰성 있게 강제하지 못합니다**(규칙의 `get()`은 트랜잭션 격리 밖). SDK를 우회한 REST 호출로 `reservedCount` 조작을 막을 수 없음. 최종 해법은 Callable Function뿐 — MVP에서는 수용하고 백로그에 명시.
2. **횟수 차감 double-spend — 가장 신뢰 민감한 지점.** 클라이언트가 `usedCount`를 직접 씀. 규칙으로 delta ±1까지는 강제 가능하지만 "그 증가에 대응하는 예약이 실제 생성됐는지"는 검증 불가. 현재 방어: 결정적 docId + `countConsumed` 스냅샷 + delta 제한. 궁극: `reserveClass`/`cancelReservation` Callable Function으로 이관하고 `memberships`는 클라이언트 write 전면 금지.
3. **보안 규칙 방향** — `gyms/**` read만 허용, write 금지(단 `sessions` 하위는 `reservedCount` delta ±1 제한, `capacity` 변경 금지). `users/{uid}/**`는 본인만. `reservations/{id}`는 `userId == auth.uid` + **생성 시 id가 `auth.uid + '_'`로 시작하는지 검증**(위조 ID로 타인 슬롯 점거 방지). 개발용 "전체 허용" 규칙이 릴리스에 섞이지 않도록 Phase 8 필수 통과.
4. **Apple 심사** — 3rd-party 소셜 로그인 제공 시 Sign in with Apple 의무(4.8) → 충족. 단 **앱 내 계정 삭제 기능이 필수(5.1.1(v))이며 현재 요구사항에 없음** → "회원 탈퇴"(Auth 계정 삭제 + `users/{uid}`·예약 정리 + 카카오 unlink)를 **백로그 필수 항목**으로. 없으면 리젝.
5. **Kakao 커스텀 토큰 공백** — 4장 참조. 익명 브리지는 기기 변경 시 데이터 유실이 확정적 결함.
6. **타임존** — 기기 로컬 타임존 신뢰 금지. `gym.timeZone='Asia/Seoul'` 고정, `dateKey`는 항상 KST 기준 생성, Firestore에는 UTC Timestamp 저장, 표시 시점에만 KST 변환. "지난 슬롯 예약 불가"를 기기 시계로만 판정하면 시계를 되돌려 우회 가능 → 규칙에 `request.time < resource.data.startAt` 병행.
7. **빌드 환경 (첫 빌드에서 판명)** — AGP 9.0.1 + Kotlin 2.3.20에 Firebase/Kakao SDK 조합이 미검증. 깨지면 `android/settings.gradle.kts`에서 AGP 8.7~8.9로 다운그레이드가 가장 빠른 우회. `google_sign_in` 7.x API 변경 주의. desugaring 누락 시 local_notifications 빌드 실패. Podfile 미생성 상태 주의.
8. **기타** — 날짜 전환 시 리스너 누적 방지(`autoDispose`). FCM 발송 서버가 없어 Phase 9 검증은 콘솔 테스트 메시지로만 가능(iOS 시뮬레이터는 푸시 수신 불가, 실기기 필요). `firebase_options.dart`는 생성물이므로 수기 수정 금지. `google-services.json`은 비밀키가 아니지만 저장소 공개 예정이면 `.gitignore` 정책을 미리 결정.

---

## 최종 검증 (End-to-End)

```bash
flutter analyze                 # 0 issues
flutter test                    # 도메인/유스케이스/위젯 전체 통과
flutter run                     # 실기기 권장 (iOS 푸시는 실기기 필수)
```
시나리오: 로그아웃 상태 실행 → 로그인 화면 → Google 로그인 → 홈에 "등록된 박스 없음" → **+** → 더미 박스 A 선택, 횟수권 10회 → 홈에 카드 1개 → 탭 → "10회 남음" + 버튼 4개(3개 준비중) → **수업 예약** → 날짜 선택 → 8개 슬롯 카드(`잔여 0/25`) → 06:00 예약 → **토스트 "예약이 완료되었습니다"** → 뒤로 ← → 상세에 "9회 남음" → 다시 예약 화면 → 취소 → 상세에 "10회 남음" 복귀. 각 화면 좌상단 ← 동작 확인, 홈에는 ← 없음.

동시성: 에뮬레이터/기기 2대에서 같은 슬롯을 동시에 예약 → 정원이 초과되지 않는지. capacity를 2로 임시 조정해 마감 상태 확인.
