import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teddys_trainers/app/app.dart';
import 'package:teddys_trainers/core/time/kst.dart';
import 'package:teddys_trainers/features/auth/presentation/login_screen.dart';
import 'package:teddys_trainers/features/home/presentation/home_screen.dart';

/// End-to-end smoke coverage over the real widget tree. `AppConfig.useFirebase`
/// defaults to false, so the app wires itself to the in-memory backend and the
/// whole flow is exercisable without Firebase.
void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: TeddysTrainersApp()));
    await tester.pumpAndSettle();
  }

  Future<void> signIn(WidgetTester tester) async {
    await tester.tap(find.byKey(LoginScreen.googleButtonKey));
    await tester.pumpAndSettle();
  }

  testWidgets('로그아웃 상태에서는 로그인 화면이 보인다', (tester) async {
    await pumpApp(tester);

    expect(find.text('Google로 시작하기'), findsOneWidget);
    expect(find.byKey(LoginScreen.kakaoButtonKey), findsOneWidget);
  });

  testWidgets('카카오 버튼을 누르면 미지원 안내가 뜬다', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byKey(LoginScreen.kakaoButtonKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));

    expect(find.textContaining('카카오 로그인은 아직 지원되지 않습니다'), findsOneWidget);
    // Still on the login screen — the tap must not sign anyone in.
    expect(find.byKey(LoginScreen.googleButtonKey), findsOneWidget);
  });

  testWidgets('로그인하면 홈의 빈 상태가 보이고 뒤로가기 버튼은 없다', (tester) async {
    await pumpApp(tester);
    await signIn(tester);

    expect(find.text('등록된 크로스핏 박스가 없습니다'), findsOneWidget);
    expect(
      find.byType(BackButton),
      findsNothing,
      reason: '홈은 스택의 루트라 뒤로가기가 없어야 합니다',
    );
  });

  testWidgets('센터를 등록하면 홈에 카드가 생기고 하위 화면에는 뒤로가기가 있다',
      (tester) async {
    await pumpApp(tester);
    await signIn(tester);

    await tester.tap(find.byKey(HomeScreen.addGymButtonKey));
    await tester.pumpAndSettle();

    // Child route of home, so the back arrow is drawn automatically.
    expect(find.byType(BackButton), findsOneWidget);
    expect(find.text('크로스핏 강남 박스'), findsOneWidget);
    expect(find.text('크로스핏 성수 박스'), findsOneWidget);

    await tester.tap(find.text('크로스핏 강남 박스'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('10회 횟수권'));
    await tester.pumpAndSettle();

    expect(find.text('등록된 크로스핏 박스가 없습니다'), findsNothing);
    expect(find.text('10회 남음'), findsOneWidget);
  });

  testWidgets('예약하면 횟수가 차감되고 완료 토스트가 뜬다', (tester) async {
    await pumpApp(tester);
    await signIn(tester);

    // Register a count pass.
    await tester.tap(find.byKey(HomeScreen.addGymButtonKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('크로스핏 강남 박스'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10회 횟수권'));
    await tester.pumpAndSettle();

    // Open the gym, then the booking screen.
    await tester.tap(find.text('크로스핏 강남 박스').first);
    await tester.pumpAndSettle();
    expect(find.text('10회 남음'), findsWidgets);

    await tester.tap(find.byKey(GymDetailKeys.reserve));
    await tester.pumpAndSettle();

    expect(find.text('잔여 25 / 25'), findsWidgets);

    // Move to tomorrow so no slot has already started — booking a past class is
    // refused by design, which would make this test depend on the clock.
    final tomorrow = todayKst().add(const Duration(days: 1));
    await tester.tap(find.text('${tomorrow.day}'));
    await tester.pumpAndSettle();

    // The 06:00 slot is first in the list, so it is always built.
    await tester.tap(find.text('오전 6:00'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));

    expect(find.textContaining('예약이 완료되었습니다'), findsOneWidget);
    expect(find.text('잔여 24 / 25'), findsOneWidget);
    expect(find.text('9회 남음'), findsWidgets);
  });

  testWidgets('말로 예약하면 확인을 거쳐 예약된다', (tester) async {
    await pumpApp(tester);
    await signIn(tester);

    await tester.tap(find.byKey(HomeScreen.addGymButtonKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('크로스핏 강남 박스'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10회 횟수권'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('크로스핏 강남 박스').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(GymDetailKeys.reserve));
    await tester.pumpAndSettle();

    await tester.tap(find.text('말로 예약'));
    await tester.pumpAndSettle();

    // Tomorrow's 06:00 is always ahead of now, so the clock cannot flake this.
    await tester.enterText(find.byType(TextField), '내일 아침 6시');
    await tester.pump();
    await tester.tap(find.text('확인하기'));
    await tester.pumpAndSettle();

    // Nothing is booked yet — the member confirms first.
    expect(find.text('이렇게 예약할까요?'), findsOneWidget);
    expect(find.text('9회 남음'), findsNothing);

    await tester.tap(find.text('1건 예약하기'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 750));

    expect(find.text('이렇게 예약할까요?'), findsNothing, reason: '시트는 닫혀야 합니다');
    expect(find.textContaining('1건 예약이 완료되었습니다'), findsOneWidget);
    expect(find.text('9회 남음'), findsWidgets);
  });

  testWidgets('알아듣지 못한 문장은 예약하지 않고 되묻는다', (tester) async {
    await pumpApp(tester);
    await signIn(tester);

    await tester.tap(find.byKey(HomeScreen.addGymButtonKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('크로스핏 강남 박스'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10회 횟수권'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('크로스핏 강남 박스').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(GymDetailKeys.reserve));
    await tester.pumpAndSettle();

    await tester.tap(find.text('말로 예약'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '파이썬으로 정렬 코드 짜줘');
    await tester.pump();
    await tester.tap(find.text('확인하기'));
    await tester.pumpAndSettle();

    expect(find.text('이렇게 예약할까요?'), findsNothing);
    expect(find.textContaining('구체적으로'), findsOneWidget);
    expect(find.text('10회 남음'), findsWidgets, reason: '횟수가 줄면 안 됩니다');
  });
}

/// Mirrors the key declared on the detail screen so the test reads clearly.
class GymDetailKeys {
  const GymDetailKeys._();
  static const reserve = Key('gym-detail-reserve');
}
