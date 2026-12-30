import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:firebase_auth/firebase_auth.dart';
import '../services/auth_service.dart';

/// ChangeNotifier that manages authentication state for the whole app.
/// Exposes [login], [register], and [logout] methods, as well as
/// loading and error state for the UI.
class AuthProvider extends ChangeNotifier {
  final AuthService _authService = AuthService();

  User? _user;
  bool _isLoading = false;
  String? _errorMessage;

  User? get user => _user;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get isLoggedIn => _user != null;

  AuthProvider() {
    // Reactively track Firebase auth state changes
    _authService.authStateChanges.listen((user) {
      _user = user;
      notifyListeners();
    });
  }

  Future<bool> login(String email, String password) async {
    _setLoading(true);
    try {
      await _authService.login(email, password);
      _setLoading(false);
      return true;
    } on FirebaseAuthException catch (e) {
      if (kDebugMode) debugPrint('[AuthProvider] Login error: ${e.code} — ${e.message}');
      _errorMessage = _friendlyError(e.code);
      _setLoading(false);
      return false;
    } catch (e) {
      if (kDebugMode) debugPrint('[AuthProvider] Unexpected login error: $e');
      _errorMessage = 'An unexpected error occurred. Please try again.';
      _setLoading(false);
      return false;
    }
  }

  Future<bool> register(String fullName, String email, String password) async {
    _setLoading(true);
    try {
      await _authService.register(fullName, email, password);
      _setLoading(false);
      return true;
    } on FirebaseAuthException catch (e) {
      if (kDebugMode) debugPrint('[AuthProvider] Register error: ${e.code} — ${e.message}');
      _errorMessage = _friendlyError(e.code);
      _setLoading(false);
      return false;
    } catch (e) {
      if (kDebugMode) debugPrint('[AuthProvider] Unexpected register error: $e');
      _errorMessage = 'An unexpected error occurred. Please try again.';
      _setLoading(false);
      return false;
    }
  }

  Future<void> logout() async {
    await _authService.logout();
  }

  void _setLoading(bool value) {
    _isLoading = value;
    if (value) _errorMessage = null;
    notifyListeners();
  }

  String _friendlyError(String code) {
    switch (code) {
      case 'user-not-found':
        return 'No account found with this email.';
      case 'wrong-password':
        return 'Incorrect password. Please try again.';
      case 'invalid-credential':
        return 'Invalid email or password. Please try again.';
      case 'email-already-in-use':
        return 'This email is already registered.';
      case 'weak-password':
        return 'Password must be at least 6 characters.';
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'too-many-requests':
        return 'Too many attempts. Please try again later.';
      case 'network-request-failed':
        return 'Network error. Please check your connection.';
      default:
        return 'An error occurred. Please try again.';
    }
  }
}
