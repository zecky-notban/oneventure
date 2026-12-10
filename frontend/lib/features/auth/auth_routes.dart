/// Route names for the auth screens.
///
/// Keeping them in one place lets the sign-up screen pop both itself and the
/// login screen it was opened from, without importing the login screen.
abstract final class AuthRoutes {
  static const String login = 'auth/login';
  static const String signup = 'auth/signup';
  static const String forgotPassword = 'auth/forgot-password';
}
