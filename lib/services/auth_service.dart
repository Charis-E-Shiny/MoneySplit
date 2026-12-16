import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../env.dart';
import '../models.dart';
import 'contacts_service.dart';
import 'db_service.dart';

class AuthService {
  static final _auth = FirebaseAuth.instance;

  static Future<void> _saveProfile(User u, {String? name}) {
    return FirebaseFirestore.instance.collection('users').doc(u.uid).set({
      'name': name ?? u.displayName ?? (u.email ?? 'Friend').split('@').first,
      'email': u.email,
      'photoUrl': u.photoURL,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  static Future<void> signUp(String name, String email, String password) async {
    final c = await _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);
    await c.user!.updateDisplayName(name.trim());
    await _saveProfile(c.user!, name: name.trim());
  }

  static Future<void> signIn(String email, String password) async {
    final c = await _auth.signInWithEmailAndPassword(email: email.trim(), password: password);
    await _saveProfile(c.user!);
  }

  static Future<void> google() async {
    final g = GoogleSignIn(
      scopes: const ['email'],
      serverClientId: Env.hasGoogleClientId ? Env.googleWebClientId : null,
    );
    final acc = await g.signIn();
    if (acc == null) throw PvError('Google sign-in was cancelled.');
    final a = await acc.authentication;
    final cred = GoogleAuthProvider.credential(accessToken: a.accessToken, idToken: a.idToken);
    final c = await _auth.signInWithCredential(cred);
    await _saveProfile(c.user!);
  }

  static Future<void> apple() async {
    final c = await _auth.signInWithProvider(AppleAuthProvider());
    await _saveProfile(c.user!);
  }

  static Future<void> resetPassword(String email) => _auth.sendPasswordResetEmail(email: email.trim());

  // ---------- phone verification (SMS one-time code) ----------

  /// Sends an SMS code to [e164]. On Android the code is often read
  /// automatically, in which case [autoVerified] is called with the credential.
  static Future<void> sendPhoneCode(
    String e164, {
    int? resendToken,
    required void Function(String verificationId, int? resendToken) codeSent,
    required void Function(PhoneAuthCredential credential) autoVerified,
    required void Function(String message) failed,
  }) =>
      _auth.verifyPhoneNumber(
        phoneNumber: e164,
        forceResendingToken: resendToken,
        timeout: const Duration(seconds: 60),
        verificationCompleted: autoVerified,
        verificationFailed: (e) => failed(friendly(e)),
        codeSent: codeSent,
        codeAutoRetrievalTimeout: (_) {},
      );

  static PhoneAuthCredential credential(String verificationId, String code) =>
      PhoneAuthProvider.credential(verificationId: verificationId, smsCode: code.trim());

  /// Links the verified number to the signed-in account, then publishes it
  /// for contact matching. Returns the verified number.
  static Future<String> linkPhone(PhoneAuthCredential cred) async {
    final u = _auth.currentUser!;
    try {
      if ((u.phoneNumber ?? '').isEmpty) {
        await u.linkWithCredential(cred);
      } else {
        await u.updatePhoneNumber(cred);
      }
    } on FirebaseAuthException catch (e) {
      if (e.code == 'credential-already-in-use' || e.code == 'account-exists-with-different-credential') throw PhoneTaken();
      if (e.code == 'provider-already-linked') {
        // Already verified with this account: fall through and re-publish.
      } else {
        throw PvError(friendly(e));
      }
    }
    await _auth.currentUser!.reload();
    await _auth.currentUser!.getIdToken(true); // refresh so security rules see the phone_number claim
    return Db.savePhone();
  }

  static Future<void> signOut() async {
    ContactsService.stopAutoSync();
    try {
      await GoogleSignIn().signOut();
    } catch (_) {}
    await _auth.signOut();
  }

  /// Turns Firebase error codes into plain language.
  static String friendly(Object e) {
    if (e is FirebaseAuthException) {
      switch (e.code) {
        case 'invalid-email':
          return 'That email address does not look right.';
        case 'user-not-found':
        case 'wrong-password':
        case 'invalid-credential':
          return 'Email or password is incorrect.';
        case 'email-already-in-use':
          return 'An account with this email already exists. Try logging in.';
        case 'weak-password':
          return 'Choose a password with at least 6 characters.';
        case 'network-request-failed':
          return 'No internet connection. Check your network and retry.';
        case 'operation-not-allowed':
          final m = (e.message ?? '').toLowerCase();
          if (m.contains('region')) {
            return 'SMS to this country is blocked in Firebase. Allow it under Authentication → Settings → SMS region policy.';
          }
          if (m.contains('billing')) {
            return 'Sending SMS needs the Firebase Blaze plan, or add this number under Phone → "Phone numbers for testing".';
          }
          return 'This sign-in method is not enabled in Firebase Authentication.';
        case 'too-many-requests':
          return 'Too many attempts. Wait a few minutes and try again.';
        case 'invalid-phone-number':
          return 'That mobile number does not look right.';
        case 'invalid-verification-code':
          return 'That code is not right. Check the SMS and try again.';
        case 'session-expired':
        case 'code-expired':
          return 'The code expired. Tap Resend to get a new one.';
        case 'quota-exceeded':
          return 'SMS limit reached for now. Try again later.';
        case 'app-not-authorized':
        case 'missing-client-identifier':
        case 'invalid-app-credential':
          return 'Phone verification is not set up for this app yet. Add the SHA-1/SHA-256 keys in Firebase (see README).';
        default:
          return e.message ?? 'Sign-in failed (${e.code}).';
      }
    }
    final s = e.toString();
    if (s.contains('ApiException: 10') || s.contains('sign_in_failed')) {
      return 'Google sign-in is not configured for this app. Add your SHA-1 key and Web client ID (see README, Step 1).';
    }
    return s.replaceFirst('Exception: ', '');
  }
}
