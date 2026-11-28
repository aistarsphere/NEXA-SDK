import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nexa_example/assistant/app_strings.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// Settings → Voice call → Diagnostics: the configuration the current (or
/// last) call runs with, exactly as the gateway reports it
/// (`NexaVoiceController.effectiveConfig`). Read-only. A value the server did
/// not send shows "Unknown"; nothing is filled in from the app.
class VoiceDiagnosticsSection extends StatelessWidget {
  const VoiceDiagnosticsSection({
    required this.state,
    this.onRefresh,
    super.key,
  });

  final ValueListenable<NexaVoiceEffectiveConfigState> state;

  /// Reads the configuration again (`refreshEffectiveConfig`).
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<NexaVoiceEffectiveConfigState>(
        valueListenable: state,
        builder: (context, s, _) => _Body(state: s, onRefresh: onRefresh),
      );
}

class _Body extends StatelessWidget {
  const _Body({required this.state, required this.onRefresh});

  final NexaVoiceEffectiveConfigState state;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final c = state.config;
    String? time(DateTime? t) => t?.toUtc().toIso8601String();
    String? flag(bool? b) => b == null ? null : (b ? s.yes : s.no);
    final rows = <(String, String?)>[
      (s.diagSessionId, state.voiceSessionId),
      (s.diagProfileName, c?.configuration.profileName),
      (s.diagProfileCode, c?.configuration.profileCode),
      (s.diagProfileVersion, c?.configuration.version?.toString()),
      (s.diagActivatedAt, time(c?.configuration.activatedAt)),
      (s.diagSource, c?.source),
      (s.diagSttProvider, c?.stt.provider),
      (s.diagSttModel, c?.stt.model),
      (s.diagLlmProvider, c?.llm.provider),
      (s.diagLlmModel, c?.llm.model),
      (s.diagTtsProvider, c?.tts.provider),
      (s.diagTtsModel, c?.tts.model),
      (s.diagTtsVoice, c?.tts.voice),
      (s.diagIsolationMode, c?.isolation.mode),
      (s.diagIsolationEnabled, flag(c?.isolation.enabled)),
      (
        s.diagIsolationRuntime,
        switch (c?.isolation.runtime.state) {
          null || VoiceIsolationRuntimeState.unknown => null,
          final known => s.isolationRuntime(known),
        },
      ),
      (s.diagIsolationDetail, c?.isolation.runtime.detail),
      (s.diagResolvedAt, time(c?.resolvedAt)),
      (s.diagFetchedAt, time(state.fetchedAt)),
    ];
    final canRefresh = onRefresh != null && state.voiceSessionId != null;
    return Column(
      key: const Key('voice_diagnostics'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(s.diagnostics, style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          _status(s),
          key: const Key('voice_diagnostics_status'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: state.status == NexaEffectiveConfigStatus.unavailable
                ? scheme.error
                : scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        for (final (label, value) in rows)
          _Row(label: label, value: value, unknown: s.unknown),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key('voice_diagnostics_copy'),
              onPressed: () => _copy(context),
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: Text(s.copyDiagnostics),
            ),
            if (canRefresh)
              OutlinedButton.icon(
                key: const Key('voice_diagnostics_refresh'),
                onPressed: state.refreshing ? null : () => onRefresh!(),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(s.refresh),
              ),
          ],
        ),
      ],
    );
  }

  String _status(AppStrings s) => switch (state.status) {
    NexaEffectiveConfigStatus.none => s.diagNoCall,
    NexaEffectiveConfigStatus.loading => s.diagLoading,
    NexaEffectiveConfigStatus.available =>
      state.refreshing ? s.diagLoading : s.diagAvailable,
    NexaEffectiveConfigStatus.unavailable => s.diagUnavailable(
      s.unavailableReason(state.reason),
      lastKnown: state.config != null,
    ),
  };

  Future<void> _copy(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final copied = AppStrings.of(context).diagnosticsCopied;
    await Clipboard.setData(ClipboardData(text: voiceDiagnosticsText(state)));
    messenger?.showSnackBar(SnackBar(content: Text(copied)));
  }
}

/// One label / value pair. The label follows the reading direction; the
/// value (ids, model names, ISO times) is always left-to-right.
class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value, required this.unknown});

  final String label;
  final String? value;
  final String unknown;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final known = value != null;
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 8),
      child: Semantics(
        container: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (known)
              SelectableText(
                value!,
                textDirection: TextDirection.ltr,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              )
            else
              Text(
                unknown,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontStyle: FontStyle.italic,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Plain-text form for support (copied to the clipboard). Stable English
/// keys whatever the app language; `unknown` for any value the server did
/// not send. Contains no secrets: the payload has none.
String voiceDiagnosticsText(NexaVoiceEffectiveConfigState state) {
  final c = state.config;
  String v(Object? x) => switch (x) {
    null => 'unknown',
    final DateTime t => t.toUtc().toIso8601String(),
    _ => '$x',
  };
  return [
    'NEXA voice diagnostics',
    'status: ${state.status.name}'
        '${state.reason == null ? '' : ' (${state.reason!.name})'}',
    'voice_session_id: ${v(state.voiceSessionId)}',
    'source: ${v(c?.source)}',
    'configuration.profile_name: ${v(c?.configuration.profileName)}',
    'configuration.profile_code: ${v(c?.configuration.profileCode)}',
    'configuration.version: ${v(c?.configuration.version)}',
    'configuration.activated_at: ${v(c?.configuration.activatedAt)}',
    'stt.provider: ${v(c?.stt.provider)}',
    'stt.model: ${v(c?.stt.model)}',
    'llm.provider: ${v(c?.llm.provider)}',
    'llm.model: ${v(c?.llm.model)}',
    'tts.provider: ${v(c?.tts.provider)}',
    'tts.model: ${v(c?.tts.model)}',
    'tts.voice: ${v(c?.tts.voice)}',
    'isolation.mode: ${v(c?.isolation.mode)}',
    'isolation.enabled: ${v(c?.isolation.enabled)}',
    'isolation.runtime.state: ${v(c?.isolation.runtime.state.wire)}',
    'isolation.runtime.detail: ${v(c?.isolation.runtime.detail)}',
    'isolation.runtime.at: ${v(c?.isolation.runtime.at)}',
    'resolved_at: ${v(c?.resolvedAt)}',
    'generated_at: ${v(c?.generatedAt)}',
    'fetched_at: ${v(state.fetchedAt)}',
    'sdk: $nexaSdkVersion',
  ].join('\n');
}
