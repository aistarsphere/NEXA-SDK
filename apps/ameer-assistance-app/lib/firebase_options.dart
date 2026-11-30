// PLACEHOLDER: no Firebase project is configured for AMEER yet.
//
// `flutterfire configure` replaces this file with the generated options
// (see docs/NOTIFICATIONS.md, "Firebase setup"). Until then push
// notifications are off: `AmeerFirebase.options` catches the
// UnsupportedError below and the app runs without Firebase.
// ignore_for_file: type=lint

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform =>
      throw UnsupportedError('Firebase is not configured for AMEER yet.');
}
