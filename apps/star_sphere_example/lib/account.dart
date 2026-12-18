import 'package:flutter/foundation.dart';

/// Stands in for the host app's own sign-in state (any auth method). The
/// SDK never sees it; only the credential provider reads it.
final class HostAccount extends ChangeNotifier {
  HostAccount({String? user}) : _user = user;

  String? _user;

  /// The signed-in user of the host app, or null.
  String? get user => _user;

  /// The host's own session token for [user], sent to the company backend
  /// to mint Star Sphere tokens. A real app takes it from its login flow;
  /// here a development value from `--dart-define=COMPANY_DEV_SESSION`.
  String? get companySession => _user == null
      ? null
      : const String.fromEnvironment('COMPANY_DEV_SESSION');

  set user(String? value) {
    _user = value;
    notifyListeners();
  }
}
