/// Route names and paths in one place.
///
/// Gym detail and booking are nested under home on purpose: that is what makes
/// go_router rebuild the full stack (홈 → 상세 → 예약) even when a screen is
/// entered directly from a notification deep link, which in turn is what makes
/// the AppBar draw its back arrow automatically.
class AppRoutes {
  const AppRoutes._();

  static const splashPath = '/splash';
  static const loginPath = '/login';
  static const homePath = '/';

  static const splash = 'splash';
  static const login = 'login';
  static const home = 'home';
  static const gymPicker = 'gymPicker';
  static const gymDetail = 'gymDetail';
  static const reserve = 'reserve';

  /// Relative to home.
  static const gymPickerRelative = 'gyms/select';
  static const gymDetailRelative = 'gyms/:gymId';
  static const reserveRelative = 'reserve';
}
