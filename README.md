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

## Firebase 연결하기

아직 프로젝트가 없으므로 아래 절차가 필요합니다. **앱 ID는 이미 `kr.teddystrainers.app`으로 변경**되어 있으니 콘솔에도 이 값을 등록하세요.

1. [Firebase 콘솔](https://console.firebase.google.com)에서 프로젝트 생성
2. **Firestore Database 만들기** → 프로덕션 모드 → 위치 **`asia-northeast3`(서울)**
   ※ 리전은 이후 변경 불가
3. **Authentication → Sign-in method**에서 **Google**, **Apple** 사용 설정
4. CLI 준비
   ```bash
   npm install -g firebase-tools
   firebase login
   dart pub global activate flutterfire_cli
   ```
5. 프로젝트 루트에서
   ```bash
   flutterfire configure --project=<프로젝트ID> --platforms=android,ios
   ```
6. **Android SHA 등록 (Google 로그인 필수)**
   ```bash
   cd android && ./gradlew signingReport
   ```
   SHA-1/SHA-256을 콘솔에 추가한 뒤 `google-services.json`을 **다시 받아 교체**하세요. 빠뜨리면 `ApiException: 10`으로 실패합니다.
7. **iOS**: Xcode에서 `Push Notifications`, `Background Modes → Remote notifications`, `Sign in with Apple` capability를 추가하고, `Info.plist`의 `CFBundleURLTypes`에 `GoogleService-Info.plist`의 `REVERSED_CLIENT_ID`를 넣으세요. `ios/Podfile`은 `flutter run`을 한 번 돌리면 생성되며, 생성 후 `platform :ios, '15.0'` 주석을 해제하고 `pod install` 합니다.
8. **APNs 키**: Apple Developer에서 `.p8` 키를 만들어 Firebase 클라우드 메시징에 업로드
9. 보안 규칙 배포
   ```bash
   firebase deploy --only firestore:rules
   ```
10. 더미 센터 2개를 콘솔에 입력 (`InMemoryBackend.seedGyms()`의 값과 동일하게 맞추면 됩니다)

## 주의: 프로젝트 위치

이 프로젝트는 `~/develop/` 아래에 있어야 합니다. `~/Documents`·`~/Desktop`·`~/Downloads`·iCloud Drive는 macOS TCC 보호 대상이라, Gradle처럼 프로세스를 깊게 스폰하는 빌드 도구가 `Operation not permitted`로 실패할 수 있습니다. (실제로 `~/Documents`에서 이 문제를 겪고 옮겼습니다.)

## 남은 작업

- **카카오 로그인** — Firebase Auth에 Kakao 제공자가 없어 Cloud Functions의 Custom Token 발급이 선행되어야 합니다. 현재는 버튼만 노출하고 "지원되지 않습니다"로 안내하며, 착수 시 `AuthRepository.signInWithKakao()` 한 곳만 채우면 됩니다.
- **FCM 발송 서버** — 앱은 토큰 등록과 수신(포그라운드/백그라운드)만 구현되어 있습니다. 수업 시작 전에 실제로 알림을 보내려면 예약을 훑어 발송하는 Cloud Function이 필요합니다. FCM에는 클라이언트 예약 발송 기능이 없습니다.
- **정원·차감의 서버 강제** — `firestore.rules`의 주석 참고. 규칙만으로는 완전히 막을 수 없어, 최종적으로는 `reserve`/`cancel`을 Callable Function으로 옮기고 클라이언트의 `memberships`·`sessions` 쓰기를 금지해야 합니다.
- **회원 탈퇴** — 소셜 로그인이 있는 앱은 App Store 심사 규정(5.1.1(v))상 앱 내 계정 삭제가 필수입니다. 없으면 리젝됩니다.
- **Android 실기기 빌드 검증** — `flutter build apk`를 아직 완주하지 못했습니다. AGP 9.0.1 + Kotlin 2.3.20 조합에서 Firebase 플러그인 빌드가 깨지면 `android/settings.gradle.kts`의 AGP를 8.7~8.9로 낮추는 것이 가장 빠른 우회입니다.
