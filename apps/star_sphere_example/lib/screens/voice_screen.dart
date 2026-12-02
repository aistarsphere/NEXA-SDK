import 'package:flutter/material.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// Live voice: the SDK's capsule, plus the controller used directly.
class VoiceScreen extends StatelessWidget {
  const VoiceScreen({required this.client, super.key});

  final StarSphereClient client;

  @override
  Widget build(BuildContext context) {
    final voice = client.voice;
    return ValueListenableBuilder<NexaVoiceState>(
      valueListenable: voice.state,
      builder: (context, state, _) => Column(
        children: [
          Expanded(child: client.voiceView()),
          ListTile(
            title: Text('phase: ${state.phase.name}'),
            subtitle: state.error == null
                ? null
                : Text('error: ${state.error!.code.name}'),
          ),
          OverflowBar(
            alignment: MainAxisAlignment.center,
            children: [
              FilledButton(
                onPressed: state.isActive ? null : voice.start,
                child: const Text('Start'),
              ),
              OutlinedButton(
                onPressed: state.isActive ? voice.toggleMute : null,
                child: Text(state.muted ? 'Unmute' : 'Mute'),
              ),
              OutlinedButton(
                onPressed: state.isActive ? voice.end : null,
                child: const Text('End'),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
