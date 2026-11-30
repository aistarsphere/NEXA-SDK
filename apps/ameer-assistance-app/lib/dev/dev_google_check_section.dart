import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:nexa_example/ameer/ameer_config.dart';
import 'package:nexa_example/ameer/google_id_tokens.dart';

/// DEBUG BUILDS ONLY: checks the Google side of AMEER sign-in without AMEER
/// Backend. Runs `authenticate()` with `GOOGLE_WEB_CLIENT_ID` and shows the
/// ID token's `aud`, `azp` and `iss` (client ids, not user data). The token
/// is discarded: never sent anywhere, never logged; the Google account is
/// signed out again afterwards.
class DevGoogleCheckSection extends StatefulWidget {
  const DevGoogleCheckSection({super.key, this.google});

  /// Tests inject a fake.
  final GoogleIdTokens? google;

  static bool get available =>
      kDebugMode && AmeerConfig.googleWebClientId.isNotEmpty;

  @override
  State<DevGoogleCheckSection> createState() => _DevGoogleCheckSectionState();
}

class _DevGoogleCheckSectionState extends State<DevGoogleCheckSection> {
  late final GoogleIdTokens _google =
      widget.google ??
      GoogleSignInIdTokens(serverClientId: AmeerConfig.googleWebClientId);
  bool _busy = false;
  String? _result;

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _result = null;
    });
    String result;
    try {
      final claims = idTokenAudienceClaims(await _google.signIn());
      final web = claims['aud'] == AmeerConfig.googleWebClientId;
      result =
          'aud=${claims['aud']}${web ? ' (web client: ok)' : ' (NOT the web client)'}\n'
          'azp=${claims['azp']}\n'
          'iss=${claims['iss']}';
      debugPrint('[google check] aud ok=$web');
      try {
        await _google.signOut();
      } on Object {
        // Best effort.
      }
    } on GoogleSignInFailed catch (e) {
      result = 'failed: ${e.kind.name} (${e.code ?? '-'})';
      debugPrint('[google check] $result');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Google sign-in check (dev)', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            'Runs Google authenticate() only. The ID token is not sent '
            'anywhere.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('dev_google_check'),
            onPressed: _busy ? null : _run,
            child: Text(_busy ? 'Checking…' : 'Check Google sign-in'),
          ),
          if (_result case final r?) ...[
            const SizedBox(height: 8),
            SelectableText(
              r,
              key: const Key('dev_google_check_result'),
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
              ),
            ),
          ],
        ],
      ),
    );
  }
}
