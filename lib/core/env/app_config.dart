/// Selects which backend the app talks to.
///
/// The Firebase project has not been created yet, so the app defaults to an
/// in-memory backend that seeds the same dummy data the real one would hold.
/// That keeps the whole flow — login, gym registration, booking — runnable
/// today without any console setup.
///
/// Once `flutterfire configure` has been run, launch with:
///
///     flutter run --dart-define=USE_FIREBASE=true
class AppConfig {
  const AppConfig._();

  static const bool useFirebase = bool.fromEnvironment('USE_FIREBASE');
}
