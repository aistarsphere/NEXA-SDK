import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nexa_example/assistant/app_strings.dart';
import 'package:nexa_sdk/nexa_sdk.dart';

/// Settings: what the server actually used for the current (or last)
/// voice call. Only server values are shown; a missing value is "Unknown"
/// and is never filled from local settings. Times are UTC.
class VoiceConfigSection extends StatelessWidget {
  const VoiceConfigSection({required this.voice, super.key});

  final NexaVoiceController voice;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    return ValueListenableBuilder<NexaVoiceConfigReading?>(
      valueListenable: voice.effectiveConfig,
      builder: (context, reading, _) {
        if (reading == null) {
          return Card(
            child: ListTile(
              key: const Key('settings_voice_config_none'),
              leading: const Icon(Icons.tune_rounded),
              title: Text(s.voiceConfigNone),
            ),
          );
        }
        final c = reading.config;
        String v(String? x) => x ?? s.unknown;
        String model(VoiceModelChoice? m) =>
            m == null ? s.unknown : '${v(m.provider)} · ${v(m.model)}';
        final profile = c.configuration;
        final iso = c.isolation;
        final rows = <(String, String)>[
          (s.voiceConfigSession, reading.voiceSessionId),
          (
            s.voiceConfigProfile,
            profile == null
                ? s.unknown
                : [
                    v(profile.name),
                    if (profile.version != null)
                      s.voiceConfigVersion(profile.version!),
                  ].join(' · '),
          ),
          (s.voiceConfigStt, model(c.stt)),
          (s.voiceConfigLlm, model(c.llm)),
          (s.voiceConfigTts, model(c.tts)),
          (s.voiceConfigVoice, v(c.tts?.voice)),
          (
            s.voiceConfigIsolation,
            iso == null ? s.unknown : '${v(iso.mode)} · ${v(iso.runtimeState)}',
          ),
          (s.voiceConfigReadAt, _utc(reading.readAt)),
        ];
        return Card(
          key: const Key('settings_voice_config'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (label, value) in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 140,
                          child: Text(
                            label,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Expanded(
                          // Ids, model names and times read left to right
                          // in Arabic too.
                          child: SelectableText(
                            value,
                            textDirection: TextDirection.ltr,
                            textAlign: TextAlign.start,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    key: const Key('settings_voice_config_refresh'),
                    onPressed: () => unawaited(voice.refreshEffectiveConfig()),
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(s.voiceConfigRefresh),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  static String _utc(DateTime t) {
    final u = t.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${u.year}-${two(u.month)}-${two(u.day)} '
        '${two(u.hour)}:${two(u.minute)}:${two(u.second)} UTC';
  }
}
