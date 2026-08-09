# CLAUDE.md

이 파일은 Claude Code(claude.ai/code)가 이 저장소에서 작업할 때 참고하는 지침입니다.

## 프로젝트

크로스핏 박스(센터) 회원용 Flutter 앱. 로그인 → 내 센터 목록 → 수강권 확인 → 수업 예약.
실제로 동작하는 기능은 **수업 예약**이고, 수강권 구매·굿즈 구매·문의하기는 자리만 있고 "준비 중"입니다.

Firebase 프로젝트가 **아직 없습니다.** 기본값은 인메모리 백엔드라 콘솔 설정 없이 전체 흐름이 실행됩니다.
설정 절차와 남은 작업 목록은 `README.md`, 설계 근거와 Phase 계획은 `PLAN.md`에 있습니다.

## 명령

```bash
flutter pub get
flutter run                                  # 인메모리 (기본값)
flutter run --dart-define=USE_FIREBASE=true  # Firestore

flutter analyze                              # 0 issues 유지
flutter test
flutter test test/domain/session_generator_test.dart          # 단일 파일
flutter test --plain-name "정원이 차면 더 이상 예약되지 않는다"     # 단일 테스트
dart format .
```

Dart SDK `^3.12.2`, Flutter stable. 플랫폼은 Android·iOS·Linux·macOS·Web·Windows가 열려 있지만
실제 대상은 **Android/iOS**입니다. applicationId/bundleId는 `kr.teddystrainers.app`.

## 구조

```
lib/
├── app/          라우팅(go_router), 테마, MaterialApp
├── core/         백엔드 전환(di), 에러, KST 시간 유틸, 공용 UI, FCM
├── data/         인메모리 백엔드, Firestore 매퍼
└── features/     auth · gym · membership · home · reservation
                  각 feature는 domain / data / presentation 3레이어

functions/        parseBooking Callable Function (TypeScript).
                  Anthropic API 키가 존재하는 유일한 곳.
```

의존 방향은 `presentation → domain ← data`. **`domain`은 Flutter도 Firebase도 import하지 않습니다** —
순수 Dart로 테스트되는 것이 이 레이어의 존재 이유이므로 `material.dart`나 `cloud_firestore`를 끌어들이지 마세요.

## 지켜야 할 규약

**백엔드 전환은 `core/di/repository_providers.dart` 한 곳에서만.**
`AppConfig.useFirebase`(=`--dart-define=USE_FIREBASE`)로 Firestore/인메모리 구현을 고릅니다.
그 위 레이어는 도메인 인터페이스만 봅니다. 화면이나 프로바이더에서 `AppConfig`를 직접 참조하지 마세요.

**인메모리 백엔드는 목(mock)이 아닙니다.** `InMemoryBackend`는 Firestore 구현과 **같은 `ReservationRules`**를
호출합니다. 예약 규칙을 바꿀 때는 규칙 함수만 고치면 양쪽에 동시에 반영됩니다 — 한쪽에 조건문을 덧대지 마세요.

**예약 카운터에 `FieldValue.increment`를 쓰지 마세요.** `FirestoreReservationRepository`는
`runTransaction` 안에서 세션 카운터를 읽고 **읽은 값 + 1**을 명시적으로 씁니다. `increment`로 바꾸면
그 필드가 충돌 감지에서 빠져 정원 상한 검사가 무력화됩니다. `WriteBatch`도 조건 검사를 못 해 대체 불가입니다.

**문서 ID는 결정적입니다.** 중복 등록·중복 예약 차단과 재시도 멱등성이 여기에 걸려 있습니다.

| 컬렉션 | 문서 ID |
|---|---|
| `users/{uid}/memberships` | `{gymId}` |
| `gyms/{gymId}/sessions` | `{yyyyMMdd}_{classTimeId}` |
| `reservations` | `{uid}_{gymId}_{yyyyMMdd}_{classTimeId}` |

**`ClassTime.id`는 `'0600'` 같은 시각 문자열이고 리스트 인덱스가 아닙니다.** 세션·예약 ID가 여기서
파생되므로, 시간표를 바꿀 때는 새 id를 추가하고 기존 슬롯을 `weekdays: []`로 비활성화하세요.

**취소 시 횟수 복구는 수강권 종류가 아니라 예약 문서의 `countConsumed` 스냅샷으로 판단합니다.**
예약과 취소 사이에 수강권을 바꿔도 쓰지 않은 횟수가 복구되면 안 되기 때문입니다.

**`parseBooking`의 출력 스키마에 자유 텍스트 필드를 추가하지 마세요.** 응답은 슬롯 목록과 `ok`/`no_match`/`ambiguous`/`out_of_scope` enum뿐이고, 사용자에게 보일 문구는 앱이 만듭니다. 이 스키마가 "훔친 엔드포인트를 무료 LLM으로 쓰는 것"을 막는 유일한 구조적 방어이고, `reply` 같은 문자열 필드 하나가 그 방어를 통째로 무력화합니다. 안내 문구를 늘려야 하면 enum 케이스를 늘리세요.

**AI는 제안만 하고 판정은 하지 않습니다.** 파서가 돌려준 슬롯은 `buildAiBookingPlan`이 후보로 바꾸고, 실제 허용 여부는 언제나 `ReservationRules`와 트랜잭션이 정합니다. 미리보기의 잔여 좌석은 참고값이라 이걸 근거로 예약을 확정하지 마세요.

**시간은 KST 고정 +9 오프셋** (`core/time/kst.dart`, 한국은 서머타임 없음 → `timezone` 패키지 미사용).
Firestore에는 항상 UTC 저장, 표시할 때만 KST 변환, `dateKey`(yyyyMMdd)는 항상 KST 기준.

## 상태 관리

Riverpod 3. **codegen(freezed/riverpod_generator) 미도입** — Dart 3 `sealed class` + 패턴 매칭으로
union이 해결되고 매퍼는 수기로 충분합니다. 이 규모에서 build_runner는 순손실이니 도입하지 마세요.

- **읽기**는 `StreamProvider.family` — Firestore 실시간 반영을 그대로 쓰고 수동 refresh를 없앱니다.
  Riverpod 3에서는 autoDispose가 기본이라 날짜 전환 시 리스너가 누적되지 않습니다.
- **쓰기**는 `AsyncNotifier` (`ReservationController` 참고). 성공 시 토스트, 실패 시 예외 → 한글 메시지.
- family 키는 `typedef GymDay = ({String gymId, String dateKey})`처럼 **record**로 잡습니다 — 값 동등성이
  공짜라 구독이 중복되지 않습니다.

## 에러 처리

사용자에게 보일 수 있는 실패는 전부 `core/error/app_exception.dart`의 `sealed AppException` 하위 타입이고,
**한글 문구를 예외가 들고 있습니다.** 화면에서 에러 타입으로 분기하지 말고 `messageOf(error)`를 쓰세요.
새 실패 케이스가 생기면 여기에 클래스를 추가하는 것이 유일한 자리입니다.

## 테스트

- `test/domain/` — 순수 도메인 (세션 생성, 수강권 잔여 계산). 가장 값싸고 회귀 방지 효과가 큽니다.
- `test/usecases/` — 예약/취소 플로우를 인메모리 백엔드로 검증 (정원 마감, 횟수 차감, 중복 예약, 이중 환불 방지).
- `test/widget_test.dart` — 실제 위젯 트리 위의 E2E 스모크. `AppConfig.useFirebase`가 false라 그냥 돕니다.

⚠️ `fake_cloud_firestore`의 `runTransaction`은 충돌/재시도를 재현하지 못합니다. 진짜 오버부킹 검증은
Firebase 에뮬레이터에 병렬 write하는 통합 테스트가 필요하고, 단위 테스트는 "로직이 옳다"까지만 보장합니다.

## 기타

- `pubspec.yaml`이 의존성·에셋의 단일 출처입니다. `pubspec.lock`을 손으로 고치지 마세요.
- `.metadata`는 Flutter 툴이 관리합니다. `firebase_options.dart`(아직 없음)도 생성물이라 수기 수정 금지.
- 이 프로젝트는 `~/develop/` 아래에 있어야 합니다. `~/Documents`·`~/Desktop` 등은 macOS TCC 보호 대상이라
  Gradle 빌드가 `Operation not permitted`로 실패합니다 (실제로 겪고 옮긴 이력).
