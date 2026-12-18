import 'package:google_sign_in/google_sign_in.dart';

import '../api/api_client.dart';

/// Gets a Google ID token for the MediCue API (POST /auth/google).
///
/// An interface so tests can fake Google's account picker.
abstract class GoogleIdentity {
  /// Opens Google's account picker. Returns the ID token, or null when the
  /// user closed the picker without choosing an account.
  Future<String?> idToken();

  /// Forgets the chosen account, so the picker shows again next time.
  Future<void> signOut();
}

/// The real picker, from the google_sign_in package.
///
/// [serverClientId] is the *Web* OAuth client ID: Google puts it in the ID
/// token's audience, and the backend only accepts that audience
/// (GOOGLE_CLIENT_IDS). Android also needs an Android OAuth client with this
/// app's package name and signing SHA-1 in the same Google Cloud project.
class GoogleSignInIdentity implements GoogleIdentity {
  final String serverClientId;
  Future<void>? _initialized;

  GoogleSignInIdentity(this.serverClientId);

  // initialize() may only run once per app run.
  Future<void> _ready() =>
      _initialized ??= GoogleSignIn.instance.initialize(serverClientId: serverClientId);

  @override
  Future<String?> idToken() async {
    try {
      await _ready();
      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        throw const ApiException(0, 'GOOGLE_UNSUPPORTED', 'Google sign-in is not available on this device.');
      }
      final account = await GoogleSignIn.instance.authenticate();
      final token = account.authentication.idToken;
      if (token == null) {
        throw const ApiException(0, 'GOOGLE_NO_TOKEN', 'Google did not return a sign-in token. Try again.');
      }
      return token;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        return null;
      }
      throw ApiException(0, 'GOOGLE_${e.code.name.toUpperCase()}',
          'Google sign-in did not work on this phone (${e.code.name}).');
    }
  }

  @override
  Future<void> signOut() async {
    // Always, even if this run never opened the picker. Google keeps the chosen
    // account on the phone, not in this object, so after the app restarts and
    // signs back in from the saved token, _initialized is null while the
    // account is still there. Skipping the sign-out then left the next person
    // to open the app able to tap "Continue with Google" straight into the
    // account of the one who just logged out.
    await _ready();
    await GoogleSignIn.instance.signOut();
  }
}
