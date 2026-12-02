import 'package:star_sphere_example/account.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// Offline demo only: pretends to be the company backend. Issues fake,
/// short-lived tokens for the signed-in host user and reports "signed out"
/// the way a real backend would. No secrets, no network.
final class DemoAuthProvider implements StarSphereAuthProvider {
  DemoAuthProvider(this.account);

  final HostAccount account;
  int _issued = 0;

  @override
  Future<SessionCredential> fetchSessionCredential() async {
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final u = account.user;
    if (u == null) throw const StarSphereSignedOutException('demo_signed_out');
    _issued++;
    return SessionCredential(
      token: 'demo_${u}_$_issued',
      expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 5)),
      scopes: const {'chat:session', 'voice:session'},
    );
  }
}
