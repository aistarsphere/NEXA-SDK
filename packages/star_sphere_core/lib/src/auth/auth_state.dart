/// Thrown by the host's auth provider (`fetchSessionCredential`) when the
/// user is **signed out**: for example the company backend answered 401
/// after one refresh of its own session, or 403 (`account_disabled` /
/// `subject_blocked`).
///
/// The SDK does not retry it. It stops renewing: no further provider calls
/// until the host calls `resumeAuthentication()`. It also closes the chat
/// session and voice call and reports [StarSphereAuthState.signedOut].
/// Device data is not wiped; the host calls `signOut()` for that.
///
/// Any other exception from the provider is treated as **transient** and
/// retried with back-off.
final class StarSphereSignedOutException implements Exception {
  const StarSphereSignedOutException([this.reason]);

  /// The host's reason code, such as `session_expired` or `account_disabled`.
  /// Used only for diagnostics, never shown to the user.
  final String? reason;

  @override
  String toString() =>
      'StarSphereSignedOutException(${reason ?? 'signed_out'})';
}

/// Authentication state of the SDK, as far as the SDK can know it.
enum StarSphereAuthState {
  /// No credential fetched yet (after initialisation or
  /// `resumeAuthentication()`).
  unknown,

  /// The host provider issued a credential.
  authenticated,

  /// The host reported the user signed out, or `signOut()` ran. The SDK makes
  /// no provider calls until `resumeAuthentication()`.
  signedOut,
}
