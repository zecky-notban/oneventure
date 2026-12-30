import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'local_cache.dart';
import 'models.dart';

class UserAccount {
  final String name;
  final String email;
  final UserRole role;

  /// Municipality an LGU Admin reviews for; null for other roles.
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

class AuthException implements Exception {
  final String message;
  AuthException(this.message);

  @override
  String toString() => message;
}

/// Backend-backed auth; cached session works offline, but auth actions require the server.
class AuthService extends ChangeNotifier {
  AuthService._();

  static final AuthService instance = AuthService._();

  /// Public demo credentials seeded in the database and advertised on the login screen.
  static const String demoEmail = 'juan@smartour.ph';
  static const String demoPassword = 'bagnet123';
  static const String demoAdminEmail = 'admin@smartour.ph';
  static const String demoAdminPassword = 'admin123';

  UserAccount? _current;

  /// Guards in-flight requests so a slow response cannot resurrect a signed-out session.
  int _requestEpoch = 0;

  bool _sessionReady = false;

  bool get sessionReady => _sessionReady;
  bool get signedIn => _current != null;
  UserAccount? get current => _current;
  bool get isAdmin => _current?.role == UserRole.admin;
  bool get isLguAdmin => _current?.role == UserRole.lguAdmin;
  String? get municipality => _current?.municipality;
  bool get isPlaceOwner => _current?.role == UserRole.placeOwner;

  void cancelPendingAuth() {
    _requestEpoch++;
  }

  static bool isValidEmail(String value) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value.trim());

  /// Restores the persisted session; the cached account works offline and is revalidated.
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
          // Token genuinely invalid: sign out.
          _current = null;
          ApiClient.instance.setToken(null);
          await LocalCache.instance.clearSession();
        }
        // Network error: keep cached session for offline use.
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

  /// Returns whether the server logged the code instead of emailing it (OTP_DEV_CONSOLE).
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

  /// Returns whether the server logged the code instead of emailing it.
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

  /// Returns whether the server logged the code instead of emailing it.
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

  /// A new email requires the code sent by [requestEmailChangeCode].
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

  void signOut() {
    _requestEpoch++;
    ApiClient.instance.setToken(null);
    unawaited(LocalCache.instance.clearSession());
    if (_current == null) return;
    _current = null;
    notifyListeners();
  }
}
