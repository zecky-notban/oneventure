import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'local_cache.dart';
import 'models.dart';

/// A signed-in account.
class UserAccount {
  final String name;
  final String email;
  final UserRole role;

  /// Municipality an LGU Admin reviews for. Null for other roles.
  final String? municipality;

  const UserAccount({
    required this.name,
    required this.email,
    this.role = UserRole.traveler,
    this.municipality,
  });

  UserAccount copyWith({
    String? name,
    String? email,
    UserRole? role,
    String? municipality,
  }) {
    return UserAccount(
      name: name ?? this.name,
      email: email ?? this.email,
      role: role ?? this.role,
      municipality: municipality ?? this.municipality,
    );
  }
}

/// Thrown by [AuthService] when sign-in, sign-up, or a profile change fails.
class AuthException implements Exception {
  final String message;
  AuthException(this.message);

  @override
  String toString() => message;
}

/// Account management backed entirely by the FastAPI backend (bcrypt + JWT
/// against the Users table).
///
/// The session token is persisted, so a restart restores it; an offline device
/// keeps the *cached* session (and its cached trips) but every auth action
/// needs the server — there is no hardcoded fallback.
class AuthService extends ChangeNotifier {
  AuthService._();

  static final AuthService instance = AuthService._();

  /// Credentials advertised on the login screen. These accounts exist in the
  /// seeded database; the strings are public by design.
  static const String demoEmail = 'juan@smartour.ph';
  static const String demoPassword = 'bagnet123';
  static const String demoAdminEmail = 'admin@smartour.ph';
  static const String demoAdminPassword = 'admin123';

  UserAccount? _current;

  /// Guards in-flight requests: a [signOut] / [cancelPendingAuth] bumps the
  /// epoch so a slow response cannot resurrect a session the Traveler left.
  int _requestEpoch = 0;

  bool _sessionReady = false;

  bool get sessionReady => _sessionReady;
  bool get signedIn => _current != null;
  UserAccount? get current => _current;
  bool get isAdmin => _current?.role == UserRole.admin;
  bool get isLguAdmin => _current?.role == UserRole.lguAdmin;
  String? get municipality => _current?.municipality;
  bool get isPlaceOwner => _current?.role == UserRole.placeOwner;

  /// Drops the result of any in-flight auth request.
  void cancelPendingAuth() {
    _requestEpoch++;
  }

  static bool isValidEmail(String value) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value.trim());

  /// Restores a persisted session (bearer token + account) before the first
  /// frame. The cached account is honoured immediately — an offline device
  /// keeps its cached trips — and re-validated against the server.
  Future<void> restoreSession() async {
    if (_sessionReady) return;
    final token = await LocalCache.instance.readToken();
    final cached = await LocalCache.instance.readUser();
    if (token != null && cached != null) {
      final email = (cached['email'] as String?) ?? '';
      _current = UserAccount(
        name: (cached['name'] as String?) ?? 'Traveler',
        email: email,
        role: UserRole.fromServer(cached['role'] as String?),
        municipality: cached['municipality'] as String?,
      );
      ApiClient.instance.setToken(token);
      try {
        final me = await ApiClient.instance.me();
        _current = UserAccount(
          name: (me['name'] as String?) ?? _current!.name,
          email: (me['email'] as String?) ?? email,
          role: UserRole.fromServer(me['role'] as String?),
          municipality: me['municipality'] as String?,
        );
      } on ApiException catch (error) {
        if (!error.isNetworkError) {
          // Token genuinely invalid: sign the account out.
          _current = null;
          ApiClient.instance.setToken(null);
          await LocalCache.instance.clearSession();
        }
        // Network error: keep the cached session so the app works offline.
      }
    }
    _sessionReady = true;
    notifyListeners();
  }

  Future<void> signIn({
    required String email,
    required String password,
    Duration delay = const Duration(milliseconds: 500),
  }) async {
    final epoch = _requestEpoch;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (epoch != _requestEpoch) throw AuthException('Login cancelled.');

    final key = email.trim().toLowerCase();
    final Map<String, dynamic> data;
    try {
      data = await ApiClient.instance.login(email: key, password: password);
    } on ApiException catch (error) {
      throw AuthException(error.message);
    }
    if (epoch != _requestEpoch) throw AuthException('Login cancelled.');
    _applyServerSession(data);
    notifyListeners();
  }

  /// Sends the six-digit code needed before [signUp].
  ///
  /// Returns whether the server printed the code in its own log instead of
  /// emailing it (`OTP_DEV_CONSOLE`), so the UI can say where to look.
  Future<bool> requestSignupCode(String email) async {
    final key = email.trim().toLowerCase();
    if (!isValidEmail(key)) throw AuthException('Enter a valid email.');
    try {
      final data = await ApiClient.instance.requestSignupCode(key);
      return data['dev_console'] == true;
    } on ApiException catch (error) {
      throw AuthException(error.message);
    }
  }

  /// Sends a password-reset code to the account email. Returns whether the
  /// server logged the code instead of emailing it.
  Future<bool> requestPasswordReset(String email) async {
    final key = email.trim().toLowerCase();
    if (!isValidEmail(key)) throw AuthException('Enter a valid email.');
    try {
      final data = await ApiClient.instance.requestPasswordReset(key);
      return data['dev_console'] == true;
    } on ApiException catch (error) {
      throw AuthException(error.message);
    }
  }

  /// Sets a new password with the emailed reset code.
  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    final key = email.trim().toLowerCase();
    if (newPassword.length < 6) {
      throw AuthException('New password must be at least 6 characters.');
    }
    try {
      await ApiClient.instance.resetPassword(
        email: key,
        code: code.trim(),
        newPassword: newPassword,
      );
    } on ApiException catch (error) {
      throw AuthException(error.message);
    }
  }

  Future<void> signUp({
    required String name,
    required String email,
    required String password,
    UserRole accountType = UserRole.traveler,
    String? municipality,
    String? code,
    Duration delay = const Duration(milliseconds: 700),
  }) async {
    if (accountType == UserRole.lguAdmin) {
      throw AuthException(
        'LGU Admin accounts are made by the oneVenture Admin. Ask your '
        'municipal office for an account.',
      );
    }
    final epoch = _requestEpoch;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (epoch != _requestEpoch) throw AuthException('Sign up cancelled.');

    final key = email.trim().toLowerCase();
    final Map<String, dynamic> data;
    try {
      data = await ApiClient.instance.signup(
        name: name.trim(),
        email: key,
        password: password,
        accountType: switch (accountType) {
          UserRole.placeOwner => 'place_owner',
          _ => 'traveler',
        },
        municipality: municipality,
        code: code,
      );
    } on ApiException catch (error) {
      throw AuthException(error.message);
    }
    if (epoch != _requestEpoch) throw AuthException('Sign up cancelled.');
    _applyServerSession(data);
    notifyListeners();
  }

  void _applyServerSession(Map<String, dynamic> data) {
    final sessionUser = data['user'] as Map<String, dynamic>;
    _current = UserAccount(
      name: (sessionUser['name'] as String?) ?? 'Traveler',
      email: (sessionUser['email'] as String?) ?? '',
      role: UserRole.fromServer(sessionUser['role'] as String?),
      municipality: sessionUser['municipality'] as String?,
    );
    final token = data['access_token'] as String?;
    ApiClient.instance.setToken(token);
    if (token != null) {
      unawaited(LocalCache.instance.saveToken(token));
      unawaited(LocalCache.instance.saveUser(sessionUser));
    }
  }

  /// Sends a code to the new address before a profile email change. Returns
  /// whether the server logged the code instead of emailing it.
  Future<bool> requestEmailChangeCode(String email) async {
    final key = email.trim().toLowerCase();
    if (!isValidEmail(key)) throw AuthException('Enter a valid email.');
    try {
      final data = await ApiClient.instance.requestEmailChangeCode(key);
      return data['dev_console'] == true;
    } on ApiException catch (error) {
      throw AuthException(error.message);
    }
  }

  /// Updates the signed-in account's name and email. A new email needs the
  /// code sent to that address by [requestEmailChangeCode].
  Future<void> updateProfile({
    required String name,
    required String email,
    String? code,
  }) async {
    final current = _current;
    if (current == null) throw AuthException('You are not logged in.');

    final cleanName = name.trim();
    final key = email.trim().toLowerCase();
    if (cleanName.isEmpty) throw AuthException('Enter your name.');
    if (!isValidEmail(key)) throw AuthException('Enter a valid email.');

    try {
      final data = await ApiClient.instance.updateProfile(
        name: cleanName,
        email: key,
        code: code,
      );
      _current = UserAccount(
        name: (data['name'] as String?) ?? cleanName,
        email: (data['email'] as String?) ?? key,
        role: current.role,
        municipality: current.municipality,
      );
      notifyListeners();
    } on ApiException catch (error) {
      throw AuthException(error.message);
    }
  }

  /// Replaces the signed-in account's password after checking the current one.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final current = _current;
    if (current == null) throw AuthException('You are not logged in.');
    if (newPassword.length < 6) {
      throw AuthException('New password must be at least 6 characters.');
    }

    try {
      await ApiClient.instance.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
    } on ApiException catch (error) {
      throw AuthException(error.message);
    }
  }

  /// Ends the session; [AuthGate] routes back to the login screen.
  void signOut() {
    _requestEpoch++;
    ApiClient.instance.setToken(null);
    unawaited(LocalCache.instance.clearSession());
    if (_current == null) return;
    _current = null;
    notifyListeners();
  }
}
