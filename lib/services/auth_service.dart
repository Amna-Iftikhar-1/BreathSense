import 'package:firebase_auth/firebase_auth.dart';

/// Thin wrapper around FirebaseAuth for login, register, and logout operations.
class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;

  User? get currentUser => _auth.currentUser;

  Stream<User?> get authStateChanges => _auth.authStateChanges();

  Future<UserCredential> login(String email, String password) async {
    return await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
  }

  /// Creates a new account. Full name is stored as the display name.
  Future<UserCredential> register(
      String fullName, String email, String password) async {
    final credential = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    // Persist display name so ProfileScreen can show it
    await credential.user?.updateDisplayName(fullName.trim());
    return credential;
  }

  Future<void> logout() async {
    await _auth.signOut();
  }
}
